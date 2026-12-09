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
            let name = "cover-" + Format.fnv1a64Hex("\(server.machine)|\(thumb)") + ".jpg"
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
            store.removeCovers(keeping: snapshot)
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
            pushActivity(isFake: isFake)
            Task { [weak self] in
                guard let self = self else { return }
                let song = await self.writer.songStarted(info, isPlaying: wasPlaying, isLiked: liked)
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
    }

    // The queue was cleared (sign-out): the Live Activity goes away, the widget keeps the last song.
    func stopped() {
        lastKey = nil
        lastPlaying = nil
        lastSong = nil
        lastLiked = nil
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
        } else {
            endActivity()
        }
    }

    // Called when "Close it when paused" changes. Turning it on while paused closes the activity;
    // turning it on or off while playing changes nothing visible. Never starts one while paused.
    // Batch 8: one of the island / lock screen options (Batch8Keys) changed in Settings.
    // Pushes the Live Activity again so the change shows at once; nothing when the activity is off.
    func islandOptionsChanged() {
        // TODO(B1): push the activity with the new fields (see liveActivityCloseSettingChanged).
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
        let state = GufyActivityAttributes.ContentState(
            title: song.title, artist: song.artist, coverFile: song.coverFile, tint: song.tint,
            isPlaying: lastPlaying ?? false, elapsed: lastElapsed, duration: lastDuration,
            start: lastStart ?? Date(), liked: lastLiked, speed: lastSpeed,
            mixAt: (lastPlaying ?? false) ? lastMixAt : nil)
        if !state.isPlaying && WidgetSync.liveActivityClosesOnPause {
            submit(.endAfterPause(state))
        } else {
            submit(.show(state))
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
