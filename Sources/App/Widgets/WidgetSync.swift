import Foundation
import UIKit
import WidgetKit
import ActivityKit

// Keeps the widgets, the controls and the Live Activity up to date.
//
// Battery rules (DESIGN.md "Performance and battery"): nothing here polls or runs on a timer
// (the one exception is a single 15 minute "give up" wait after a pause). The player calls in
// only when the song changes, play/pause flips or the person seeks. The snapshot is written
// only when the song changes, play/pause flips or the mixes were rebuilt, off the main thread,
// and each cover is shrunk once. Then WidgetKit is asked to reload; it does the rest.

// What the writer needs to know about a song (plain values, safe to hand to another thread).
struct WidgetSongInfo: Sendable {
    var key: String
    var title: String
    var artist: String
    var album: String
    var thumb: String?
    var server: PlexServer?     // nil in the fake library: no cover is fetched
}

actor WidgetSnapshotWriter {
    private var snapshot = WidgetSnapshot.empty
    private var loaded = false
    private var lastWritten: WidgetSnapshot?
    private var generation = 0
    private let injected: WidgetStore?
    private let reloads: Bool

    // `store` is for tests (a temporary folder, no WidgetKit reload); the app uses the App Group.
    init(store: WidgetStore? = nil, reloads: Bool = true) {
        self.injected = store
        self.reloads = reloads
    }

    private var store: WidgetStore? { injected ?? WidgetStore.shared }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let saved = store?.read() {
            snapshot = saved
            lastWritten = saved
        }
    }

    var current: WidgetSnapshot {
        loadIfNeeded()
        return snapshot
    }

    // A new song started. Returns the song as stored (with its cover file and colour).
    func songStarted(_ info: WidgetSongInfo, isPlaying: Bool, isLiked: Bool? = nil) async -> WidgetSong {
        loadIfNeeded()
        generation += 1
        let mine = generation
        let placeholder = CoverColorMath.placeholder(hash: Format.fnv1a64(info.album))
        var song = WidgetSong(id: info.key, title: info.title, artist: info.artist, album: info.album,
                              coverFile: nil, tint: WidgetTint(r: placeholder.r, g: placeholder.g, b: placeholder.b))
        snapshot = snapshot.startingSong(song, isPlaying: isPlaying)
        snapshot.isLiked = isLiked      // the new song's heart, never the old one's

        if let thumb = info.thumb, let server = info.server, let store = store {
            let name = WidgetSnapshotWriter.coverName(thumb: thumb, server: server)
            let all = [snapshot.current].compactMap { $0 } + snapshot.recent
            let known = all.first(where: { $0.coverFile == name })?.tint
            if store.hasCover(name), let tint = known {
                song.coverFile = name
                song.tint = tint
            } else if let made = await WidgetCoverMaker.make(thumb: thumb, server: server) {
                try? store.writeCover(made.jpeg, name: name)
                song.coverFile = name
                song.tint = made.tint
            }
        }
        // A newer song started while the cover was being made: it writes the file, not this one.
        guard mine == generation else { return song }
        if snapshot.current?.id == song.id { snapshot.current = song }
        persist()
        return song
    }

    // The file name of a song's small cover picture in the shared folder.
    static func coverName(thumb: String, server: PlexServer) -> String {
        return "cover-" + Format.fnv1a64Hex("\(server.machine)|\(thumb)") + ".jpg"
    }

    // Batch 8: the next songs in the queue, for the big home widget. A cover is used only if its file
    // is already there (nothing is fetched for these); otherwise the picture is nil.
    func upNextChanged(_ infos: [WidgetSongInfo]) {
        loadIfNeeded()
        let known = [snapshot.current].compactMap { $0 } + snapshot.recent + (snapshot.upNext ?? [])
        var list: [WidgetSong] = []
        for info in infos.prefix(WidgetSnapshot.upNextLimit) {
            var cover: String?
            if let thumb = info.thumb, let server = info.server, let store = store {
                let name = WidgetSnapshotWriter.coverName(thumb: thumb, server: server)
                if store.hasCover(name) { cover = name }
            }
            let tint = cover.flatMap { name in known.first(where: { $0.coverFile == name })?.tint }
            list.append(WidgetSong(id: info.key, title: info.title, artist: info.artist, album: info.album,
                                   coverFile: cover, tint: tint))
        }
        guard snapshot.upNext != list else { return }
        snapshot.upNext = list
        persist()
    }

    func playingChanged(_ isPlaying: Bool) {
        loadIfNeeded()
        guard snapshot.isPlaying != isPlaying else { return }
        snapshot.isPlaying = isPlaying
        persist()
    }

    // The heart of the current song changed (only if `key` is still the current song).
    func likeChanged(key: String, liked: Bool) {
        loadIfNeeded()
        guard snapshot.current?.id == key, snapshot.isLiked != liked else { return }
        snapshot.isLiked = liked
        persist()
    }

    func mixChanged(id: String?, name: String?) {
        loadIfNeeded()
        guard snapshot.topMixID != id || snapshot.topMixName != name else { return }
        snapshot.topMixID = id
        snapshot.topMixName = name
        persist()
    }

    // Writes the file (only if something changed) and asks WidgetKit and Control Center to reload.
    private func persist() {
        guard snapshot != lastWritten else { return }
        lastWritten = snapshot
        guard let store = store else { return }
        do {
            try store.write(snapshot)
            store.removeCovers(keeping: snapshot, extra: Set((snapshot.upNext ?? []).compactMap { $0.coverFile }))
        } catch {
            Log.shared.write("widget snapshot write failed")
            return
        }
        guard reloads else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.likeControl)
    }
}

// Makes the small cover picture (about 300 px, JPEG) and its colour, off the main thread.
enum WidgetCoverMaker {
    static let side = 300

    static func make(thumb: String, server: PlexServer) async -> (jpeg: Data, tint: WidgetTint)? {
        return await Task.detached(priority: .utility) { () -> (jpeg: Data, tint: WidgetTint)? in
            guard let data = await originalData(thumb: thumb, server: server),
                  let image = LockScreenStill.downsample(data, maxPixel: side),
                  let jpeg = image.jpegData(compressionQuality: 0.75) else { return nil }
            let colour = CoverColorSampler.mainColour(of: image)
            let tint = colour.map { WidgetTint(r: $0.r, g: $0.g, b: $0.b) }
                ?? WidgetTint(r: 0.5, g: 0.2, b: 0.4)
            return (jpeg, tint)
        }.value
    }

    // A picture the app already has on disk (no new network use), else one request to Plex.
    private static func originalData(thumb: String, server: PlexServer) async -> Data? {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("covers", isDirectory: true)
        for size in [300, 600, 150, 900, 1400] {
            let key = Format.fnv1a64Hex("\(server.machine)|\(thumb)|\(size)")
            if let data = try? Data(contentsOf: folder.appendingPathComponent(key + ".img")) { return data }
        }
        guard let request = PlexClient.coverRequest(server: server, thumb: thumb, side: side) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return data
    }
}

@MainActor
final class WidgetSync {
    static let shared = WidgetSync()

    private let writer = WidgetSnapshotWriter()
    private var lastKey: String?
    private var lastPlaying: Bool?
    private var lastStart: Date?
    private var lastElapsed = 0.0
    private var lastSpeed = 1.0
    private var lastDuration = 0.0
    private var lastSong: WidgetSong?
    private var lastLiked: Bool?
    private var lastMixAt: Date?       // when the lined-up AutoMix blend starts (nil = none)
    private var lastFake = false
    private var lastTrack: Track?
    private var lastServer: PlexServer?
    private var lastSleepEnd: Date?    // the sleep timer's stop time as last told (nil = none)

    // Batch 8 lyric line state. The line is looked up once per song; one sleeping task wakes at the
    // next line (no polling). What is pushed follows LyricPushThrottle.
    private let lyricModel = LyricsModel()
    private var lyricTimes: [Double] = []
    private var lyricTexts: [String] = []
    private var lyricLoad: Task<Void, Never>?
    private var lyricWake: Task<Void, Never>?
    private var lastLyricText: String?     // the line last pushed (nil = none)
    private var lastLyricPushAt: Date?

    private var activity: Activity<GufyActivityAttributes>?
    private var activityBegan: Date?
    private var adopted = false
    // What the Live Activity should do next. Only the newest wish is kept (see LatestValueCoalescer).
    private enum ActivityWish { case show(GufyActivityAttributes.ContentState), endAfterPause(GufyActivityAttributes.ContentState), end }
    private var wishes = LatestValueCoalescer<ActivityWish>()
    private var pauseTask: Task<Void, Never>?
    private var pausedSince: Date?

    // Setting "Gufy player on lock screen" (Settings > Widgets). Off by default: the iPhone's own
    // player shows the music, and our Live Activity would sit under it.
    nonisolated static let liveActivityKey = "liveActivity"
    nonisolated static var liveActivityEnabled: Bool {
        UserDefaults.standard.object(forKey: liveActivityKey) as? Bool ?? false
    }

    // Setting "Close it when paused": when playback pauses, iOS removes our activity after about a minute.
    nonisolated static let liveActivityClosesOnPauseKey = "liveActivityClosesOnPause"
    nonisolated static var liveActivityClosesOnPause: Bool {
        UserDefaults.standard.object(forKey: liveActivityClosesOnPauseKey) as? Bool ?? true
    }

    private static let pauseLimit: TimeInterval = 15 * 60        // end the Live Activity after this long paused
    private static let activityLife: TimeInterval = 7 * 3600     // iOS ends an activity at 8 h: start a new one before

    // The player calls this from publishNowPlaying (song change, play/pause, seek, cover loaded).
    // Most calls change nothing and return at once.
    func nowPlaying(track: Track, isPlaying: Bool, elapsed: Double, duration: Double,
                    server: PlexServer?, isFake: Bool, speed: Double = 1.0) {
        let songChanged = track.key != lastKey
        let playChanged = isPlaying != lastPlaying
        // The timer runs on wall time: elapsed song seconds take elapsed / speed of wall clock.
        let start = Date().addingTimeInterval(-PlaybackSpeed.wallSeconds(elapsed, speed: speed))
        let speedChanged = abs(speed - lastSpeed) > 0.001
        let moved = !songChanged && !playChanged && isPlaying
            && abs(start.timeIntervalSince(lastStart ?? start)) > 2
        guard songChanged || playChanged || moved || speedChanged else { return }
        lastSpeed = speed
        lastKey = track.key
        lastPlaying = isPlaying
        lastStart = start
        lastElapsed = elapsed
        lastDuration = duration
        lastFake = isFake
        lastTrack = track
        lastServer = isFake ? nil : server

        if isPlaying {
            pauseTask?.cancel()
            pausedSince = nil
        } else if playChanged || songChanged {
            pausedSince = Date()
            pauseTask?.cancel()
            pauseTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(WidgetSync.pauseLimit * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.endActivity()
            }
        }

        if songChanged {
            let info = WidgetSongInfo(key: track.key, title: track.title, artist: track.shownArtist,
                                      album: track.album, thumb: track.thumb, server: isFake ? nil : server)
            let wasPlaying = isPlaying
            let liked = AppServices.listening?.isLiked(track)
            lastLiked = liked       // set before the first push: never the old song's heart
            let key = track.key
            // Show the new title at once. The old cover is kept only if it is the same album;
            // the real cover is pushed again below when its file is ready.
            let sameAlbum = lastSong?.album == track.album
            lastSong = WidgetSong(id: track.key, title: track.title, artist: track.shownArtist, album: track.album,
                                  coverFile: sameAlbum ? lastSong?.coverFile : nil,
                                  tint: sameAlbum ? lastSong?.tint : nil)
            startLyrics(for: track)
            pushActivity(isFake: isFake)
            Task { [weak self] in
                guard let self = self else { return }
                let song = await self.writer.songStarted(info, isPlaying: wasPlaying, isLiked: liked)
                guard self.lastKey == key else { return }
                await self.writer.upNextChanged(self.upcomingInfos())
                guard self.lastKey == key else { return }
                self.lastSong = song
                // The play/pause state may have flipped while the cover was made.
                if self.lastPlaying != wasPlaying { await self.writer.playingChanged(self.lastPlaying ?? false) }
                self.pushActivity(isFake: isFake)
            }
        } else {
            if playChanged { Task { await writer.playingChanged(isPlaying) } }
            pushActivity(isFake: isFake)
        }
        // Lyrics: follow the new position, or stop waiting while paused.
        if isPlaying { lyricStep() } else { lyricWake?.cancel() }
    }

    // The queue was cleared (sign-out): the Live Activity goes away, the widget keeps the last song.
    func stopped() {
        lastKey = nil
        lastPlaying = nil
        lastSong = nil
        lastLiked = nil
        lastTrack = nil
        resetLyrics()
        pauseTask?.cancel()
        pausedSince = nil
        endActivity()
        Task { await writer.playingChanged(false) }
    }

    // The person liked or unliked a song. If it is the current one, the widget file, the like
    // control and the Live Activity follow (once each, no polling).
    func likeChanged(key: String, liked: Bool) {
        guard key == lastKey else { return }
        lastLiked = liked
        Task { await writer.likeChanged(key: key, liked: liked) }
        pushActivity(isFake: lastFake)
    }

    // The AutoMix blend was lined up, dropped or started, or play/pause or a seek moved its start.
    // Only these events reach here (never a tick). Does nothing visible while the Live Activity is
    // off or the music is paused (the next play/pause update carries it).
    func mixCountdownChanged(_ mixAt: Date?) {
        if let old = lastMixAt, let new = mixAt, abs(old.timeIntervalSince(new)) < 1 { return }
        if lastMixAt == nil && mixAt == nil { return }
        lastMixAt = mixAt
        guard WidgetSync.liveActivityEnabled, lastSong != nil, lastPlaying == true else { return }
        pushActivity(isFake: lastFake)
    }

    func mixesChanged(id: String?, name: String?) {
        Task { await writer.mixChanged(id: id, name: name) }
    }

    // Back on screen: a Live Activity can only be started from the foreground, so try again if
    // a song change while in the background could not start one; end one paused too long.
    func appBecameActive() {
        // Setting off: end any leftover Live Activity from an earlier run.
        guard WidgetSync.liveActivityEnabled else {
            endActivity()
            return
        }
        if let since = pausedSince, Date().timeIntervalSince(since) > WidgetSync.pauseLimit {
            endActivity()
        } else if activity == nil, lastPlaying == true, lastSong != nil {
            pushActivity(isFake: false)
        }
    }

    // MARK: Live Activity

    // Called when the Settings switch changes. Off: end it now. On: start one now if music is playing.
    func liveActivitySettingChanged() {
        if WidgetSync.liveActivityEnabled {
            if lastPlaying == true, lastSong != nil { pushActivity(isFake: false) }
            ensureLyrics()
        } else {
            endActivity()
        }
    }

    // Called when "Close it when paused" changes. Turning it on while paused closes the activity;
    // turning it on or off while playing changes nothing visible. Never starts one while paused.
    // Batch 8: one of the island / lock screen options (Batch8Keys) changed in Settings.
    // Pushes the Live Activity again so the change shows at once; nothing when the activity is off.
    func islandOptionsChanged() {
        if WidgetSync.lyricsWanted {
            ensureLyrics()
        } else {
            resetLyrics()
        }
        guard WidgetSync.liveActivityEnabled, lastSong != nil, !lastFake else { return }
        pushActivity(isFake: false)
        lyricStep()
    }

    // The sleep timer started, changed, was cancelled or ran out. `end` is its stop time (nil = no fixed time).
    // The island counts down by itself; this only sends the new end time, once.
    func sleepTimerChanged(_ end: Date?) {
        if let old = lastSleepEnd, let new = end, abs(old.timeIntervalSince(new)) < 1 { return }
        if lastSleepEnd == nil && end == nil { return }
        lastSleepEnd = end
        guard WidgetSync.option(Batch8Keys.islandSleep, Batch8Keys.islandSleepDefault),
              WidgetSync.liveActivityEnabled, lastSong != nil, lastPlaying == true else { return }
        pushActivity(isFake: lastFake)
    }

    func liveActivityCloseSettingChanged() {
        guard WidgetSync.liveActivityEnabled, lastSong != nil else { return }
        if lastPlaying == true || WidgetSync.liveActivityClosesOnPause { pushActivity(isFake: false) }
    }

    private func pushActivity(isFake: Bool) {
        guard !isFake else { return }
        guard WidgetSync.liveActivityEnabled else {
            // Off: nothing to do unless one might still be running (or left over from before).
            if activity != nil || !adopted { endActivity() }
            return
        }
        guard let song = lastSong else { return }
        let islandLyric = WidgetSync.option(Batch8Keys.islandLyric, Batch8Keys.islandLyricDefault)
        let lockLyric = WidgetSync.option(Batch8Keys.lockLyrics, Batch8Keys.lockLyricsDefault)
        let next = WidgetSync.option(Batch8Keys.islandUpNext, Batch8Keys.islandUpNextDefault)
            ? upcomingTracks().first : nil
        let state = GufyActivityAttributes.ContentState(
            title: song.title, artist: song.artist, coverFile: song.coverFile, tint: song.tint,
            isPlaying: lastPlaying ?? false, elapsed: lastElapsed, duration: lastDuration,
            start: lastStart ?? Date(), liked: lastLiked, speed: lastSpeed,
            mixAt: (lastPlaying ?? false) ? lastMixAt : nil,
            sleepEnd: sleepEndForState(), nextTitle: next?.title, nextArtist: next?.shownArtist,
            lyricLine: lyricForState(), lyricInIsland: islandLyric ? true : nil, lyricOnLock: lockLyric ? true : nil)
        if !state.isPlaying && WidgetSync.liveActivityClosesOnPause {
            submit(.endAfterPause(state))
        } else {
            submit(.show(state))
        }
    }

    // MARK: Batch 8 extras

    private static func option(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    // The sleep timer's stop time for the island; nil when the option is off, no timer, or it has passed.
    private func sleepEndForState() -> Date? {
        guard WidgetSync.option(Batch8Keys.islandSleep, Batch8Keys.islandSleepDefault),
              let end = AppServices.player?.sleepTimer.endsAt, end > Date() else { return nil }
        return end
    }

    // The songs after the current one, in play order.
    private func upcomingTracks() -> [Track] {
        guard let queue = AppServices.player?.queue else { return [] }
        return queue.upcoming.prefix(WidgetSnapshot.upNextLimit).map { $0.track }
    }

    private func upcomingInfos() -> [WidgetSongInfo] {
        let server = lastFake ? nil : lastServer
        return upcomingTracks().map {
            WidgetSongInfo(key: $0.key, title: $0.title, artist: $0.shownArtist, album: $0.album,
                           thumb: $0.thumb, server: server)
        }
    }

    private static var lyricsWanted: Bool {
        option(Batch8Keys.islandLyric, Batch8Keys.islandLyricDefault)
            || option(Batch8Keys.lockLyrics, Batch8Keys.lockLyricsDefault)
    }

    // The lyric line to send: only while playing, and only when a lyric option is on.
    private func lyricForState() -> String? {
        guard WidgetSync.lyricsWanted, lastPlaying == true else { return nil }
        return lastLyricText
    }

    private func resetLyrics() {
        lyricLoad?.cancel()
        lyricLoad = nil
        lyricWake?.cancel()
        lyricWake = nil
        lyricTimes = []
        lyricTexts = []
        lastLyricText = nil
        lastLyricPushAt = nil
    }

    // Looks the timed lyrics of the song up (once), then starts following them.
    private func startLyrics(for track: Track) {
        resetLyrics()
        guard WidgetSync.lyricsWanted, WidgetSync.liveActivityEnabled, !lastFake,
              let provider = AppServices.app?.lyrics else { return }
        let server = lastServer
        let key = track.key
        lyricLoad = Task { [weak self] in
            guard let self = self else { return }
            await self.lyricModel.load(track: track, server: server, provider: provider)
            guard !Task.isCancelled, self.lastKey == key else { return }
            guard case .ready(let lines, let synced) = self.lyricModel.state, synced else { return }
            self.lyricTimes = lines.map { $0.time ?? 0 }
            self.lyricTexts = lines.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            self.lyricStep()
        }
    }

    // Starts the lyric lookup for the current song if an option is on and it was not started yet.
    private func ensureLyrics() {
        guard WidgetSync.lyricsWanted, lyricLoad == nil, let track = lastTrack else { return }
        startLyrics(for: track)
    }

    // Works out the line to show now, pushes it if LyricPushThrottle allows, and sleeps until the next
    // line (or until the throttle window ends). Only the newest line is ever pushed.
    private func lyricStep() {
        lyricWake?.cancel()
        lyricWake = nil
        guard WidgetSync.lyricsWanted, WidgetSync.liveActivityEnabled, lastPlaying == true, !lastFake,
              !lyricTimes.isEmpty, let start = lastStart else { return }
        let now = Date()
        // Song seconds now = wall seconds since `start` times the speed. The song's saved sync offset applies.
        let offset = LyricSync.clean(UserDefaults.standard.double(forKey: LyricSync.key(for: lastKey ?? "")))
        let position = now.timeIntervalSince(start) * lastSpeed
        let index = LRC.currentIndex(times: lyricTimes, at: LyricSync.shownTime(playback: position, offset: offset))
        let text: String? = index.flatMap { lyricTexts[$0].isEmpty ? nil : lyricTexts[$0] }

        var wake: Date?
        switch LyricPushThrottle.decide(now: now, lastPushAt: lastLyricPushAt, lastText: lastLyricText, newText: text) {
        case .skip:
            break
        case .pushNow:
            lastLyricText = text
            lastLyricPushAt = now
            pushActivity(isFake: lastFake)
        case .pushAt(let when):
            wake = when
        }
        let nextIndex = (index ?? -1) + 1
        if lyricTimes.indices.contains(nextIndex) {
            let songSeconds = max(lyricTimes[nextIndex] + offset - position, 0.05)
            let at = now.addingTimeInterval(PlaybackSpeed.wallSeconds(songSeconds, speed: lastSpeed))
            wake = wake.map { min($0, at) } ?? at
        }
        guard let when = wake?.addingTimeInterval(0.01) else { return }
        lyricWake = Task { [weak self] in
            let wait = when.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.lyricStep()
        }
    }

    private func endActivity() {
        submit(.end)
    }

    // Remember only the newest wish; one worker loop applies them one at a time.
    private func submit(_ wish: ActivityWish) {
        guard wishes.submit(wish) else { return }
        Task { [weak self] in
            while let self = self, let next = self.wishes.takeNext() {
                switch next {
                case .show(let state): await self.apply(state)
                case .endAfterPause(let state): await self.finish(afterPause: state)
                case .end: await self.finish()
                }
            }
        }
    }

    // Keeps the one we know, ends any leftover from before the app was relaunched.
    private func adoptLeftovers() async {
        guard !adopted else { return }
        adopted = true
        for old in Activity<GufyActivityAttributes>.activities {
            if activity == nil {
                activity = old
                activityBegan = Date()
            } else {
                await old.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func apply(_ state: GufyActivityAttributes.ContentState) async {
        // The setting may have been turned off while this waited.
        guard WidgetSync.liveActivityEnabled else { return await finish() }
        await adoptLeftovers()
        // iOS ends an activity after 8 hours: start a fresh one on a song change before that.
        if let running = activity, let began = activityBegan,
           Date().timeIntervalSince(began) > WidgetSync.activityLife {
            await running.end(nil, dismissalPolicy: .immediate)
            activity = nil
        }
        if let running = activity {
            await running.update(ActivityContent(state: state, staleDate: nil))
            return
        }
        guard state.isPlaying, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: GufyActivityAttributes(),
                                            content: ActivityContent(state: state, staleDate: nil),
                                            pushType: nil)
            activityBegan = Date()
            Log.shared.write("live activity started")
        } catch {
            // Usually: the app was in the background. It is tried again when the app opens.
            Log.shared.write("live activity start failed reason=background")
        }
    }

    // Ends every Live Activity of ours (the one we hold and any leftovers).
    // With afterPause: show the paused state and let iOS remove it after about a minute (no timer here).
    private func finish(afterPause: GufyActivityAttributes.ContentState? = nil) async {
        adopted = true
        var ended = false
        for old in Activity<GufyActivityAttributes>.activities where old.activityState == .active {
            if let paused = afterPause {
                await old.end(ActivityContent(state: paused, staleDate: nil),
                              dismissalPolicy: .after(Date().addingTimeInterval(60)))
            } else {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            ended = true
        }
        activity = nil
        if ended { Log.shared.write("live activity ended") }
    }
}

// Connects the widget, Live Activity and Control Center buttons to the player.
enum WidgetBridgeSetup {
    @MainActor
    static func install() {
        PlaybackBridge.handler = { command in
            guard let player = AppServices.player else { throw GufyIntentError.notSignedIn }
            switch command {
            case .play: player.play()
            case .pause: player.pause()
            case .toggle: player.togglePlayPause()
            case .next: player.next()
            case .previous: player.previous()
            case .playTopMix:
                guard let app = AppServices.app, app.phase == .ready, let mixes = AppServices.mixes else {
                    throw GufyIntentError.notSignedIn
                }
                await mixes.ensureLoaded()
                guard let first = mixes.mixes.first else { throw GufyIntentError.emptyMix }
                let tracks = mixes.tracks(of: first)
                guard !tracks.isEmpty else { throw GufyIntentError.emptyMix }
                player.play(tracks: tracks, from: 0, shuffle: false)
            case .like, .unlike:
                // Only act on the song playing now, and only if its heart is not already as asked.
                guard let track = player.currentTrack, let listening = AppServices.listening else { break }
                let wanted = (command == .like)
                if listening.isLiked(track) != wanted { listening.toggleLike(track) }
            case .shuffleLibrary:
                guard let app = AppServices.app, app.phase == .ready else { throw GufyIntentError.notSignedIn }
                let tracks = app.index.tracks
                guard !tracks.isEmpty else { throw GufyIntentError.notFound }
                player.playShuffled(tracks: tracks)
            case .playMood(let raw):
                try await MoodMixStarter.start(moodRaw: raw)
            }
            Log.shared.write("widget button ok")
        }
    }
}
