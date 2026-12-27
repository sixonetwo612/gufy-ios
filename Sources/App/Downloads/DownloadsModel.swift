import Foundation
import SwiftUI
import AVFoundation

// Runs downloads for the app (Phase 10). One background URLSession ("gufy.downloads"), so downloads go on while the
// app is closed. Each task's taskDescription carries the song to put away (DownloadTaskInfo). Fetches one song at a
// time, in DownloadStore.missing() order, using DownloadQuality.saved().variant and PlaybackSource.make. Reuses a
// SongCache file when one exists for the same track and variant. In fake mode (-FakePlex) it "downloads" by writing
// FakeTone files, ignoring the network. Also saves each group's cover (about 600 px, through the same Plex photo
// transcoder CoverView uses).
// After an album's songs are done, its moving covers (square and tall) are kept too (see DownloadMotionPlan), one fetch
// at a time, under the same network rule as the songs. The stem mixer's masks are kept the same way (see
// DownloadMaskPlan) when signed in to the Gufy server and "Keep stem mixer data" is on.
// Battery: no timers and no polling. It only moves on when a song ends, the network changes, a setting changes, the
// library finishes loading or the app comes to the front. Logs only counts, bytes and error codes.
extension Notification.Name {
    // Posted when a song is liked or unliked or a play is recorded: the auto downloads may need to change.
    static let gufyAutoKeepInputsChanged = Notification.Name("gufy.autoKeepInputsChanged")
}

@MainActor
final class DownloadsModel: ObservableObject {
    nonisolated static let backgroundIdentifier = "gufy.downloads"

    // Bumped whenever groups, songs or progress change, so views redraw.
    @Published private(set) var revision = 0
    // Why downloading waits (DownloadPlan.pause), or nil.
    @Published private(set) var pause: DownloadPause?
    // Settings → Downloads → "Offline mode" (DownloadSettings.offlineKey).
    @Published private(set) var offline = false
    // True while the phone has no network.
    @Published private(set) var noNetwork = false
    // How many song fetches were started in this app run (the tests check nothing starts twice).
    private(set) var songsStarted = 0

    let store: DownloadStore
    // The Gufy server, set by the app (nil in tests and the demo): masks are only kept when these are there.
    var gufyClient: GufyServerClient?
    var gufyHashes: HashBook?
    var isGufySignedIn: () -> Bool = { false }

    private let app: AppModel
    private let cache = SongCache(folder: SongCache.defaultFolder())
    private let delegate: DownloadSessionDelegate
    private var session: URLSession?
    private var reattached = false             // the tasks left from an earlier run have been looked at
    private var runningKey: String?            // the song a background task is fetching now
    private var copyingKey: String?            // the song being copied from the play cache now
    private var failed = Set<String>()         // songs that failed in this app run (not tried again until a change)
    private var coverTried = Set<String>()     // covers asked for in this app run
    private var motionTried = Set<String>()    // kept moving covers attempted in this app run (by file name)
    private var motionTask: Task<Void, Never>? // the one moving cover being fetched now
    private var maskTried = Set<String>()      // songs whose masks were attempted in this app run
    private var maskTask: Task<Void, Never>?   // the one song's masks being fetched now
    private var maskPace = MaskPace()          // when the next masks may be asked for
    private var maskWait: Task<Void, Never>?   // sleeping until then (song downloads go on meanwhile)
    private var masksNotAllowed = false        // the Gufy server said 403 in this app run: stop asking
    private var fakeTask: Task<Void, Never>?
    private var autoKeepTask: Task<Void, Never>?   // the waiting (debounced) auto-keep refresh

    init(app: AppModel, store: DownloadStore = .shared) {
        self.app = app
        self.store = store
        self.delegate = DownloadSessionDelegate(store: store)
        delegate.setResultHandler { [weak self] info, stored, code in
            Task { @MainActor in self?.taskEnded(info, stored: stored, code: code) }
        }
        recomputePause()
        // A like, unlike or recorded play: look again at what to keep (debounced).
        NotificationCenter.default.addObserver(forName: .gufyAutoKeepInputsChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleAutoKeep() }
        }
        app.network.addListener { [weak self] in self?.networkChanged() }
        app.onLibraryLoaded = { [weak self] in self?.libraryLoaded() }
        if app.isFake {
            reattached = true
            kick()
        } else {
            let made = makeSession()
            session = made
            // Join tasks that kept running (or finished) while the app was closed, instead of starting twice.
            Task { [weak self] in
                let tasks = await made.allTasks
                self?.adopt(tasks)
            }
        }
    }

    // Only downloaded or cached songs can play right now.
    var playsOnlyLocal: Bool { offline || noNetwork }

    var groups: [DownloadGroup] { store.groups }

    // Nil when this album/playlist was never asked for.
    func state(kind: DownloadKind, key: String) -> DownloadProgress? {
        guard let group = store.group(kind: kind, key: key) else { return nil }
        return store.progress(of: group)
    }

    // A downloaded file exists for this track.
    func isDownloaded(trackKey: String) -> Bool {
        return store.file(forTrack: trackKey) != nil
    }

    // The track can play now: always when !playsOnlyLocal; otherwise only if downloaded or in SongCache.
    func canPlay(_ track: Track) -> Bool {
        if !playsOnlyLocal || app.isFake { return true }
        if isDownloaded(trackKey: track.key) { return true }
        guard let server = app.server else { return false }
        let wanted = [PlaybackVariant.original, PlaybackQuality.saved().variant(on: app.network.state)]
        for variant in wanted {
            guard let source = PlaybackSource.make(server: server, track: track, variant: variant,
                                                   clientID: app.plexClientID) else { continue }
            if FileManager.default.fileExists(atPath: cache.fileURL(for: source).path) { return true }
        }
        return false
    }

    // True while a song is being fetched.
    var isDownloading: Bool { runningKey != nil || copyingKey != nil || fakeTask != nil }

    func downloadAlbum(_ album: Album) {
        let group = DownloadGroup(kind: .album, key: album.id, title: album.title, subtitle: album.artist,
                                  thumb: album.thumb, trackKeys: album.tracks.map { $0.key }, addedAt: Date())
        add(group)
    }

    func downloadPlaylist(_ playlist: Playlist) {
        let thumb = playlist.tracks.first(where: { $0.thumb != nil })?.thumb
        let group = DownloadGroup(kind: .playlist, key: playlist.key, title: playlist.title, subtitle: "",
                                  thumb: thumb, trackKeys: playlist.tracks.map { $0.key }, addedAt: Date())
        add(group)
    }

    // Stops and removes one album or playlist (and its files no other group needs).
    func remove(kind: DownloadKind, key: String) {
        let deleted = store.remove(kind: kind, key: key)
        Log.shared.write("downloads removed songs=\(deleted)")
        afterRemoval()
    }

    func removeAll() {
        store.removeAll()
        Log.shared.write("downloads removed all")
        afterRemoval()
    }

    var totalBytes: Int64 { store.totalBytes }

    // Call after Settings changes quality, mobile data or offline mode (re-reads UserDefaults, pauses or resumes).
    func settingsChanged() {
        failed.removeAll()
        motionTried.removeAll()
        maskTried.removeAll()
        recomputePause()
        kick()
        scheduleAutoKeep(after: 1)
    }

    // The app came to the front: a good moment to continue (the library may have loaded since launch).
    func appBecameActive() {
        motionTried.removeAll()
        recomputePause()
        kick()
        scheduleAutoKeep()
    }

    // The library finished loading: songs that could not be looked up before can be fetched now.
    // kick() does nothing while a song is already being fetched, and obeys the pause rules.
    private func libraryLoaded() {
        recomputePause()
        kick()
        scheduleAutoKeep()
    }

    // From GufyApp's .backgroundTask(.urlSession(DownloadsModel.backgroundIdentifier)): reconnects the session and
    // returns once the system has delivered the finished downloads.
    func handleBackgroundEvents() async {
        if session == nil && !app.isFake { session = makeSession() }
        await delegate.waitForEvents()
    }

    // MARK: kept automatically (Batch 8)

    // Songs kept only by the auto rules (not part of a requested album or playlist): how many are on the phone, their size.
    var autoSummary: (songs: Int, bytes: Int64) {
        let songs = store.songs
        let only = AutoKeepSets.autoOnly(auto: store.autoKeys, groups: store.groups)
        var count = 0
        var bytes: Int64 = 0
        for key in only {
            if let song = songs[key] { count += 1; bytes += song.bytes }
        }
        return (count, bytes)
    }

    // Looks again, after a pause, so a burst of changes runs once.
    private func scheduleAutoKeep(after seconds: Double = 5) {
        autoKeepTask?.cancel()
        autoKeepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self = self else { return }
            await self.refreshAutoKeep()
        }
    }

    // Works out which songs to keep by themselves (liked songs, recent songs) and puts that in the store. The
    // normal download pipeline then fetches what is missing (same quality, mobile-data and pause rules), and
    // songs nobody wants any more are deleted unless a requested album or playlist lists them.
    func refreshAutoKeep() async {
        let defaults = UserDefaults.standard
        let autoFavourites = defaults.object(forKey: Batch8Keys.autoFavourites) as? Bool ?? Batch8Keys.autoFavouritesDefault
        let keepRecent = defaults.object(forKey: Batch8Keys.keepRecent) as? Int ?? Batch8Keys.keepRecentDefault
        var wanted = Set<String>()
        if autoFavourites || keepRecent > 0 {
            // Without the library or the history there is nothing to judge by: do not delete anything yet.
            guard let listening = AppServices.listening, !app.index.tracks.isEmpty else { return }
            let usage = await listening.usageSnapshot()
            var lastPlayed: [String: Int] = [:]
            for (key, item) in usage { lastPlayed[key] = item.lastPlayed }
            let liked = autoFavourites ? app.index.tracks.filter { listening.isLiked($0) }.map { $0.key } : []
            wanted = OfflineKeepPlan.wanted(liked: liked, recent: AutoKeepSets.recentKeys(lastPlayed: lastPlayed),
                                            keepRecent: keepRecent, autoFavourites: autoFavourites)
        }
        let before = store.autoKeys
        let onPhone = Set(store.songs.keys)
        let fetch = OfflineKeepPlan.toFetch(wanted: wanted, onPhone: onPhone)
        let remove = AutoKeepSets.removable(auto: before, wanted: wanted, groups: store.groups)
        guard wanted != before else { return }
        let deleted = store.setAuto(wanted)
        for key in fetch { failed.remove(key) }
        Log.shared.write("downloads auto kept=\(wanted.count) fetch=\(fetch.count) remove=\(remove.count) deleted=\(deleted)")
        afterRemoval()
        recomputePause()
        kick()
    }

    // MARK: adding and removing

    private func add(_ group: DownloadGroup) {
        store.add(group)
        for key in group.trackKeys { failed.remove(key) }
        revision += 1
        Log.shared.write("downloads group added songs=\(group.trackKeys.count)")
        recomputePause()
        kick()
    }

    private func afterRemoval() {
        revision += 1
        let wanted = store.missing()
        if let running = runningKey, DownloadQueue.isStale(running: running, missing: wanted) {
            cancelTasks { _ in true }
        }
        if app.isFake, wanted.isEmpty { stopFake() }
    }

    // MARK: waiting and resuming

    private func networkChanged() {
        failed.removeAll()
        motionTried.removeAll()
        maskTried.removeAll()
        recomputePause()
        kick()
    }

    // Reads the settings and the network, updates the published values, and stops the running task when the rules
    // say wait.
    private func recomputePause() {
        let defaults = UserDefaults.standard
        let offlineNow = defaults.bool(forKey: DownloadSettings.offlineKey)
        let mobile = defaults.bool(forKey: DownloadSettings.mobileDataKey)
        // The fake demo ignores the network (but still obeys Offline mode).
        let network = app.isFake
            ? NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
            : app.network.state
        let wait = DownloadPlan.pause(network: network, useMobileData: mobile, offlineMode: offlineNow)
        if offline != offlineNow { offline = offlineNow }
        if noNetwork != !network.isOnline { noNetwork = !network.isOnline }
        if pause != wait { pause = wait }
        if wait != nil {
            cancelTasks { _ in true }
            stopFake()
        }
    }

    // MARK: fetching

    // Starts the next song when nothing is running and nothing says wait.
    private func kick() {
        guard pause == nil else { return }
        if app.isFake {
            startFake()
            return
        }
        guard reattached, runningKey == nil, copyingKey == nil, maskTask == nil, let server = app.server else { return }
        fetchMissingCovers(server: server)
        // Off Wi-Fi (mobile data or a hotspot) the "Download quality on mobile data" setting may pick a smaller file.
        let network = app.network.state
        let quality = MobileDownloadQuality.effective(base: DownloadQuality.saved(), mobile: MobileDownloadQuality.saved(),
                                                      onMobileData: !network.onWiFi || network.isExpensive)
        let variant = quality.variant
        for key in DownloadQueue.candidates(missing: store.missing(), failed: failed) {
            guard let track = app.index.tracks.first(where: { $0.key == key }) else { continue }  // no longer in the library
            guard let source = PlaybackSource.make(server: server, track: track, variant: variant,
                                                   clientID: app.plexClientID) else {
                failed.insert(key)
                continue
            }
            if let file = cache.existingFile(for: source) {
                copyFromCache(key: key, file: file, variantTag: variant.tag, fileExtension: source.fileExtension)
            } else {
                startTask(key: key, source: source, variantTag: variant.tag)
            }
            return
        }
        // Nothing left to start: now is the time to keep moving covers.
        keepNextMotion()
        // Then the stem mixer masks (never while a moving cover is being fetched: one job at a time).
        if motionTask == nil { keepNextMasks() }
    }

    private func startTask(key: String, source: PlaybackSource, variantTag: String) {
        guard let session = session else { return }
        let defaults = UserDefaults.standard
        let mobile = defaults.bool(forKey: DownloadSettings.mobileDataKey)
        var request = source.request
        // The network rules go on each request: a background session cannot change them later.
        request.allowsCellularAccess = mobile
        request.allowsExpensiveNetworkAccess = mobile
        request.allowsConstrainedNetworkAccess = false
        let task = session.downloadTask(with: request)
        task.taskDescription = DownloadTaskInfo(trackKey: key, variantTag: variantTag,
                                                fileExtension: source.fileExtension).encoded()
        runningKey = key
        songsStarted += 1
        task.resume()
        Log.shared.write("downloads song started variant=\(variantTag)")
    }

    // A song that is already whole in the play cache is copied instead of fetched again.
    private func copyFromCache(key: String, file: URL, variantTag: String, fileExtension: String) {
        copyingKey = key
        songsStarted += 1
        let store = self.store
        Task { [weak self] in
            let ok = await Task.detached {
                store.store(trackKey: key, variantTag: variantTag, fileExtension: fileExtension, from: file,
                            keepSource: true)
            }.value
            guard let self = self else { return }
            self.copyingKey = nil
            if ok {
                self.revision += 1
                Log.shared.write("downloads song copied from cache")
            } else {
                self.failed.insert(key)
            }
            self.kick()
        }
    }

    // A background task ended (finished, failed or cancelled).
    private func taskEnded(_ info: DownloadTaskInfo?, stored: Bool, code: Int) {
        if let info = info, info.trackKey == runningKey { runningKey = nil }
        if stored {
            revision += 1
            Log.shared.write("downloads song stored")
        } else if code != NSURLErrorCancelled {
            if let info = info { failed.insert(info.trackKey) }
            Log.shared.write("downloads song failed code=\(code)")
        }
        kick()
    }

    // Looks at the tasks left from an earlier run: keeps one that is still wanted, cancels the others.
    private func adopt(_ tasks: [URLSessionTask]) {
        let wanted = store.missing()
        for task in tasks {
            guard let info = DownloadTaskInfo.decode(task.taskDescription),
                  runningKey == nil, task.state == .running || task.state == .suspended,
                  !DownloadQueue.isStale(running: info.trackKey, missing: wanted), pause == nil else {
                if task.state == .running || task.state == .suspended { task.cancel() }
                continue
            }
            runningKey = info.trackKey
            if task.state == .suspended { task.resume() }
        }
        reattached = true
        kick()
    }

    // Cancels the background tasks whose song matches (the delegate then reports them as cancelled).
    private func cancelTasks(where matches: @escaping @Sendable (DownloadTaskInfo) -> Bool) {
        guard let session = session, runningKey != nil else { return }
        Task {
            for task in await session.allTasks {
                if let info = DownloadTaskInfo.decode(task.taskDescription), matches(info) { task.cancel() }
            }
        }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.background(withIdentifier: DownloadsModel.backgroundIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    // MARK: covers

    // Saves the cover of every group that has none yet (once per app run each).
    private func fetchMissingCovers(server: PlexServer) {
        for group in store.groups {
            guard let thumb = group.thumb, !coverTried.contains(thumb),
                  store.coverFile(thumb: thumb) == nil else { continue }
            coverTried.insert(thumb)
            guard let request = PlexClient.coverRequest(server: server, thumb: thumb, side: 600) else { continue }
            Task { [weak self] in
                guard let result = try? await URLSession.shared.data(for: request),
                      let http = result.1 as? HTTPURLResponse, DownloadQueue.isSuccess(status: http.statusCode),
                      !result.0.isEmpty, let self = self else { return }
                self.store.storeCover(thumb: thumb, data: result.0)
                self.revision += 1
            }
        }
    }

    // MARK: moving covers

    // Keeps the next missing moving cover of a finished album, if any. One at a time; when it ends, kick() asks again.
    private func keepNextMotion() {
        guard motionTask == nil, pause == nil, MotionCoverCenter.settingIsOn else { return }
        // The tall shape is only for the lock screen, so "Fill the lock screen" off skips it.
        var kinds: [MotionKind] = [.square]
        if UserDefaults.standard.object(forKey: "lock.fillScreen") as? Bool ?? true { kinds.append(.tall) }
        let store = self.store
        let job = DownloadMotionPlan.nextJob(
            groups: store.groups, kinds: kinds,
            isComplete: { store.progress(of: $0).isComplete },
            state: { store.motionState(albumKey: $0, kind: $1) },
            tried: motionTried)
        guard let job = job else { return }
        motionTried.insert(DownloadMotionPlan.videoName(albumKey: job.albumKey, kind: job.kind))
        motionTask = Task { [weak self] in
            await self?.keepMotion(job)
            guard let self = self else { return }
            self.motionTask = nil
            self.kick()
        }
    }

    // Finds the video (the user's own cover from the Gufy server first, then Apple's, like the moving covers on
    // screen), copies it into the keep folder, or remembers that the album has none. Logs only the shape and size.
    private func keepMotion(_ job: MotionKeepJob) async {
        let tall = job.kind == .tall
        // Videos already in the cache are used as they are; otherwise they are fetched now.
        var source = await OwnMotionCoverStore.shared.videoFile(
            artist: job.artist, album: job.title, tall: tall, mayDownload: true)
        var isNone = false
        if source == nil {
            let side = tall ? Int(UIScreen.main.nativeBounds.width) : MotionRules.videoSide
            source = await AppleMotionService.shared.videoFile(
                albumKey: job.albumKey, artist: job.artist, album: job.title, kind: job.kind, side: side,
                logName: "downloads motion")
            if source == nil {
                isNone = await AppleMotionService.shared.status(albumKey: job.albumKey, kind: job.kind) == .noMotion
            }
        }
        if let source = source {
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: source.path))?[.size] as? NSNumber)?.intValue ?? 0
            let store = self.store
            let ok = await Task.detached {
                store.keepMotion(albumKey: job.albumKey, kind: job.kind, copying: source)
            }.value
            Log.shared.write("downloads motion kept kind=\(job.kind.rawValue) ok=\(ok ? 1 : 0) bytes=\(bytes)")
            if ok { revision += 1 }
        } else if isNone {
            store.markNoMotion(albumKey: job.albumKey, kind: job.kind)
            Log.shared.write("downloads motion none kind=\(job.kind.rawValue)")
        } else {
            Log.shared.write("downloads motion failed kind=\(job.kind.rawValue)")
        }
    }

    // MARK: stem mixer masks

    // Keeps the masks of the next downloaded song that has none. One at a time; when it ends, kick() asks again.
    private func keepNextMasks() {
        guard maskTask == nil, !app.isFake, let client = gufyClient, let hashes = gufyHashes,
              let server = app.server else { return }
        let gate = MaskKeepGate(
            settingOn: UserDefaults.standard.object(forKey: DownloadSettings.keepMasksKey) as? Bool ?? true,
            signedIn: isGufySignedIn(), paused: pause != nil || offline,
            lowData: app.network.state.isConstrained, notAllowed: masksNotAllowed)
        let store = self.store
        // Oldest group first, then the automatically kept songs; only songs that are downloaded.
        var seen = Set<String>()
        var candidates: [String] = []
        let have = store.songs
        for key in store.groups.flatMap({ $0.trackKeys }) + store.autoKeys.sorted()
        where have[key] != nil && seen.insert(key).inserted {
            candidates.append(key)
        }
        guard let key = DownloadMaskPlan.nextJob(candidates: candidates, gate: gate,
                                                 state: { store.maskState(trackKey: $0) }, tried: maskTried) else { return }
        guard let wait = maskPace.wait(now: Date()) else { return }
        if wait > 0 {
            guard maskWait == nil else { return }
            maskWait = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self = self else { return }
                self.maskWait = nil
                self.kick()
            }
            return
        }
        maskTried.insert(key)
        maskTask = Task { [weak self] in
            let outcome = await self?.keepMasks(trackKey: key, client: client, hashes: hashes, server: server)
            guard let self = self else { return }
            if let outcome = outcome {
                self.maskPace.finished(outcome, now: Date())
                // Busy is not this song's fault: it is asked for again after the rest time. After trouble the next song
                // goes first, so one song the server chokes on cannot hold up all the others.
                if outcome == .busy { self.maskTried.remove(key) }
                if outcome != .answered { Log.shared.write("dl masks \(outcome)") }
            }
            self.maskTask = nil
            self.kick()
        }
    }

    // Works out the song's rate and hash, fetches its masks and keeps them. Logs only the key, hash, rate and size.
    // Returns how the server took it, for the pace; nil when it was not asked.
    private func keepMasks(trackKey key: String, client: GufyServerClient, hashes: HashBook,
                           server: PlexServer) async -> MaskPace.Outcome? {
        guard let file = store.file(forTrack: key) else { return nil }
        // The rate the stem mixer will ask for is the file's own.
        let sampleRate: Double? = await Task.detached(priority: .utility) {
            (try? AVAudioFile(forReading: file))?.fileFormat.sampleRate
        }.value
        guard let rawRate = sampleRate else { return nil }   // unreadable file: try again next run
        let rate = Int(rawRate.rounded())
        guard StemRates.supported.contains(rate) else {
            skipMasks(key, reason: "rate")
            return nil
        }
        // The same song name the player uses, so the remembered hash is found again later without the server.
        let track = app.index.tracks.first(where: { $0.key == key })
        var identity = key
        var lookup: ServerHashLookup?
        let lookupTrouble = MaskLookupTrouble()
        if let track = track {
            if let original = PlaybackSource.make(server: server, track: track, variant: .original,
                                                  clientID: app.plexClientID) {
                identity = original.cacheKey
            }
            if let find = app.fileFinder(for: track) {
                lookup = ServerHashLookup(path: find, ask: { path in
                    do {
                        let found = try await client.featureHashes(files: [path])
                        if let match = found.first(where: { $0.file == path }) ?? found.first, !match.hash.isEmpty {
                            return .found(match.hash)
                        }
                        return .unknown
                    } catch GufyError.notAllowed {
                        return .unknown
                    } catch {
                        lookupTrouble.note(MaskPace.outcome(of: error))
                        return .failed
                    }
                })
            }
        }
        let hash = await hashes.hash(identity: identity, file: file, isOriginal: store.isOriginal(forTrack: key),
                                     server: lookup)
        guard let found = hash else {
            // The server could not be asked: that says nothing about the song, so no day-long note.
            if let outcome = lookupTrouble.outcome { return outcome }
            skipMasks(key, reason: "noHash")
            return .answered
        }
        let data: Data
        do {
            data = try await client.songMasks(hash: found, rate: rate)
        } catch MasksFetchError.notReady {
            skipMasks(key, reason: "notReady")
            return .answered
        } catch MasksFetchError.notAllowed {
            masksNotAllowed = true
            Log.shared.write("dl masks skipped track=\(key) reason=notAllowed")
            return .answered
        } catch {
            return MaskPace.outcome(of: error)
        }
        // Only a file that parses is kept.
        let parsed = await Task.detached(priority: .utility) { StemRates.masks(data, rate: rate) != nil }.value
        guard parsed else { return .answered }
        let store = self.store
        let saved = await Task.detached(priority: .utility) {
            store.keepMask(trackKey: key, hash: found, rate: rate, data: data)
        }.value
        guard saved else { return .answered }
        revision += 1
        Log.shared.write("dl masks kept track=\(key) hash=\(found) rate=\(rate) bytes=\(data.count)")
        return .answered
    }

    // Remembers "no masks for this song for now" and logs why.
    private func skipMasks(_ key: String, reason: String) {
        store.markMaskNotReady(trackKey: key)
        Log.shared.write("dl masks skipped track=\(key) reason=\(reason)")
    }

    // MARK: fake mode (UI tests)

    private func startFake() {
        guard fakeTask == nil else { return }
        guard !store.missing().isEmpty else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FakeDownloadTones", isDirectory: true)
        let store = self.store
        fakeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                let keys = DownloadQueue.candidates(missing: store.missing(), failed: self.failed)
                var found: Track?
                for key in keys {
                    found = self.app.index.tracks.first(where: { $0.key == key })
                    if found != nil { break }
                }
                guard let track = found else { break }
                self.songsStarted += 1
                let ok = await Task.detached { () -> Bool in
                    guard let file = FakeTone.file(for: track, in: folder) else { return false }
                    return store.store(trackKey: track.key, variantTag: PlaybackVariant.original.tag,
                                       fileExtension: "wav", from: file, keepSource: false)
                }.value
                if Task.isCancelled { return }
                if !ok { self.failed.insert(track.key) }
                self.revision += 1
                // A short pause so progress can be seen (fake mode only).
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard let self = self, !Task.isCancelled else { return }
            self.fakeTask = nil
        }
    }

    private func stopFake() {
        fakeTask?.cancel()
        fakeTask = nil
    }
}

// What went wrong while asking the server for a song's hash (written on the asking task, read after it).
private final class MaskLookupTrouble: @unchecked Sendable {
    private let lock = NSLock()
    private var value: MaskPace.Outcome?

    var outcome: MaskPace.Outcome? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func note(_ outcome: MaskPace.Outcome) {
        lock.lock()
        value = outcome
        lock.unlock()
    }
}
