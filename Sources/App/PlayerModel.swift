import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

// The one music player. All player state lives here; the screens only read it.
//
// How it works, in short:
// - The play queue is plain data (`PlayQueue`). This class keeps an AVQueuePlayer in step with it.
// - The AVQueuePlayer holds at most two songs: the one playing and the next one, so the
//   change between songs is gapless. The next song is only added once its file is on disk.
// - Songs are downloaded whole, in one burst, into the song cache: the current song first,
//   then the next two. A song that is not on disk yet is played WHILE it downloads (the
//   player reads the growing file through `SongStreamLoader`), so there is one download
//   per song and never a second stream.
// - The player never skips quietly: the queue only moves on when a song really played to
//   its end. A song that fails is retried once (from its cached file, or as the smaller
//   version when the original will not play), then skipped with a message. All of it is logged.
// - Battery: nothing here runs on a timer. The progress bar asks `elapsed()` only while it
//   is on screen, and the lock screen info is written only when something changes.
@MainActor
final class PlayerModel: ObservableObject {
    @Published private(set) var queue = PlayQueue()
    @Published private(set) var isPlaying = false {
        didSet {
            if isPlaying != oldValue {
                listening?.setPlaying(isPlaying)
                refreshMixCountdown()      // play/pause moves (or hides) "Mix in ..." in the island
            }
        }
    }
    @Published private(set) var errorMessage: String?
    // Autoplay (PlayerModel+Autoplay.swift): the queue places Autoplay added, the place it already looked at,
    // and the place whose song ended with nothing lined up (the pick then starts as soon as it is ready).
    @Published private(set) var autoplayItemIDs: Set<Int> = []
    var autoplayHandledID: Int?
    private var queueFinishedID: Int?
    // How many times setUpcomingOrder changed the order (the tests count them).
    private(set) var reorderCount = 0
    // True while an AutoMix blend is lined up for the next change of song (shows the "Mix" pill).
    @Published private(set) var blendAhead = false
    // True while "Mix into this now" waits for its blend (the "Mix" pill shows then too).
    @Published private(set) var mixNowWaiting = false

    // "Stop after this song / album": when it is reached the music stops, paused, with the next song ready.
    // Clears itself after it fires, or when a new queue is started.
    @Published var stopAfter: StopAfter? { didSet { stopAfterDidSet(oldValue) } }
    // The sleep timer. When time is up it lets the song finish (it sets `stopAfter`).
    let sleepTimer = SleepTimer()

    // AutoMix (DJ-style blends between songs). Set once by GufyApp. See the "AutoMix" section below.
    var automix: AutoMixModel? {
        didSet {
            automixBag.removeAll()
            guard let automix = automix else { return }
            // The new value arrives just after these fire, so look at it on the next turn.
            let changed: (Bool) -> Void = { [weak self] _ in
                Task { @MainActor in self?.automixSettingsChanged() }
            }
            automix.$enabled.dropFirst().sink(receiveValue: changed).store(in: &automixBag)
            automix.$gapless.dropFirst().sink(receiveValue: changed).store(in: &automixBag)
            automix.$longBlends.dropFirst().sink(receiveValue: changed).store(in: &automixBag)
            // A new style drops a blend lined up under the old one, as the switch above does.
            automix.$style.dropFirst().sink { [weak self] _ in
                Task { @MainActor in self?.automixSettingsChanged() }
            }.store(in: &automixBag)
            // "Next mix style": a blend already asked for under another style is dropped and asked again.
            automix.$nextMixStyle.dropFirst().sink { [weak self] style in
                Task { @MainActor in self?.nextMixStyleChanged(to: style) }
            }.store(in: &automixBag)
        }
    }

    var currentTrack: Track? { queue.current?.track }
    // The song playing as the Gufy server knows it (its Original file), or nil while its file is
    // not on disk yet. Used by Song info and Karaoke.
    var currentSong: BlendSong? { currentTrack.flatMap { blendSong(for: $0) } }
    var hasSong: Bool { queue.current != nil }

    let app: AppModel
    weak var listening: ListeningModel?    // counts plays for the history and Plex
    // Downloads (Phase 10): set once by GufyApp. Nil in tests; then nothing here changes.
    weak var downloads: DownloadsModel?
    // The player that is making sound. AutoMix swaps it for the spare one that held the blend (see "hand-over" below).
    private var player = AVQueuePlayer()
    private var playerBag = Set<AnyCancellable>()    // the subscriptions to `player` (replaced when it is swapped)
    private let cache = SongCache(folder: SongCache.defaultFolder())
    private let fakeFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("faketones", isDirectory: true)

    // Every AVPlayerItem gets a number, so a change of song can be told apart from my own edits.
    private var tokens: [ObjectIdentifier: Int] = [:]
    private var watchers: [ObjectIdentifier: AnyCancellable] = [:]
    private var loaders: [ObjectIdentifier: SongStreamLoader] = [:]   // keeps the file readers alive
    private var tokenCounter = 0
    private var trackedItem: AVPlayerItem?    // the item we last knew as "playing now"
    private var currentHow = ""               // "file" or "download": how the current song was loaded
    private var loadGeneration = 0            // bumped on every load, so an old retry gives up
    private var waitingForRetry = false       // a failed song is being fetched again
    private var retriedQueueID: Int?          // the queue place that already had its one retry
    private var handledFailures = Set<ObjectIdentifier>()
    private var badKeys = Set<String>()       // songs whose queued item failed: not queued again
    private var smallOnly = Set<String>()     // songs whose original would not play: use the smaller version
    private var savedPosition = 0.0           // where the current song was when the player lost it
    private var preloadTask: Task<Void, Never>?   // a preloaded song being given its audio mix before it is queued
    private var nextToken: Int?          // the number of the song queued after the current one
    private var nextQueueID: Int?        // which queue place that queued song is
    private var pendingPreload: (token: Int, id: Int, since: Date)?   // a replacement item still getting its audio mix
    private var streamBoundary: PlayerMark?     // the "30 seconds left" mark that queues a streaming next song
    private var lastBlendDrop: Date?     // when a lined-up blend was last dropped (for the gap log)
    private var itemStartedAt = Date()   // when the playing item started
    private var waitingSince: Date?      // when the player began waiting to play
    private var prefetchTask: Task<Void, Never>?
    var failuresInARow = 0
    private var resumeAfterInterruption = false
    // True once our audio session is active; see activateSession().
    private var sessionActive = false
    private var sessionGeneration = -1
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?
    private var animatedArtwork: [String: Any] = [:]   // iOS 26 moving covers, by now-playing key
    private var bag = Set<AnyCancellable>()
    private var lastLoad = Date.distantPast
    private var quietStopClear = false        // `stopAfter` is being cleared by the player itself
    private var lastPausedAt: Date?           // when the user last paused (for "play when headphones connect")
    private var fadeOutTask: Task<Void, Never>?   // the wait before a soft pause really pauses
    private var inInterruption = false        // a call or Siri has the audio right now
    private var lastShake: Date?
    private let snapshotStore = PlaybackSnapshotStore(fileURL: PlaybackSnapshotStore.defaultURL())
    private var extrasFreed = false            // the next song, blend and prefetch were given up while paused
    private var lastSnapshotSignature = ""      // the queue as last saved to disk

    // AutoMix state. A blend is "queued" when its item sits after the current song in the player,
    // and "active" while that item plays (its shown time is the item time plus `offset`).
    private struct AppliedBlend {
        let token: Int                 // the number of the blend item
        let outgoing: AVPlayerItem     // the song that ends early to make room for the blend
        let offset: Double             // add to the item's time to get the incoming song's own time
        let incomingFrom: Double       // the earliest second of the incoming song the item holds
        let outgoingEnd: Double        // seconds into the outgoing song where it stops
        let flat: URL?                 // the one file it plays (nil: the two-part composition)
        let files: [URL]               // the files this blend plays from (kept until it is over)
        let nextID: Int                // the queue place of the song the blend leads into
        let stopAt: Double             // where the outgoing song hands over, in its own item time
        let blendSeconds: Double       // how long the blend lasts (the edge visualizer sweeps its colour over it)
        var joinedAt: Double = 0       // seconds into the blend where a late hand-over joined it (0 = from the start)
        var gapless = false            // a gapless join (silence cut), not an AutoMix blend: no "Mix" pill
        var cutOutMs = 0               // silence cut from the end of the outgoing song (gapless only)
        var cutInMs = 0                // silence cut from the start of the incoming song (gapless only)
    }
    private var queuedBlend: AppliedBlend? {
        didSet {
            // A gapless join is not an AutoMix blend, so the UI must not show the badge for it.
            blendAhead = queuedBlend != nil && queuedBlend?.gapless == false
            if blendAhead { mixNowLinedUp() }
            refreshBlendGuard()
            refreshMixCountdown()
        }
    }
    private var activeBlend: (token: Int, offset: Double, incomingFrom: Double, files: [URL], flat: URL?)? {
        didSet {
            if activeBlend == nil, blendWindow != nil { blendWindow = nil }
            refreshBlendGuard()
        }
    }
    private var blendInFlight: [URL] = []           // files of a blend that is still being built
    // For the mini player edge: set once when a blend starts playing, cleared when the blend is gone.
    // The edge works out how far along it is from the clock, so nothing here ticks.
    @Published private(set) var blendWindow: EdgeBlendWindow?
    private var blendTask: Task<Void, Never>?       // the blend being made
    private var blendRun = 0                        // bumped to make older blend work give up
    private var blendBoundary: PlayerMark?                 // the "150 seconds left" mark on the song
    private var blendTried = Set<String>()          // song pairs already tried (never asked twice)
    // Gapless join state: the "20 seconds left" mark, pairs that failed for good, and what the work in `blendTask` is.
    private var gaplessMark: PlayerMark?
    private var gaplessTried = Set<String>()
    private var gaplessLoggedSkip = ""
    private var blendIsGapless = false              // the work in `blendTask` is a gapless join
    private var activeIsGapless = false             // the playing song came in through a gapless join
    private var lastNetwork: NetworkState?          // the network as of the last time we looked (for restarting downloads)
    private var blendLoggedSkip = ""
    private var automixBag = Set<AnyCancellable>()
    // "Mix into this now": the queue place waited for, and when the tap was. The deadline is one wait (no polling).
    private var mixNow: (queueID: Int, askedAt: Date)?
    private var mixNowTask: Task<Void, Never>?
    // What the blend asked for now was asked with, so a changed "Next mix style" can tell it must ask again.
    private var blendAsked = false
    private var blendAskedStyle: AutoMixStyle?

    // True for a few seconds after a song was started: background work waits for this to pass.
    var isStartingSong: Bool { Date().timeIntervalSince(lastLoad) < 4 }

    init(app: AppModel, listening: ListeningModel? = nil) {
        self.app = app
        self.listening = listening
        PlayerModel.installRemoteCommands(for: self)

        // The sleep timer asks for "stop after this song" through these two.
        sleepTimer.arm = { [weak self] in self?.armSleepStop() ?? false }
        sleepTimer.disarm = { [weak self] in self?.disarmSleepStop() }
        sleepTimer.meltIntoSoundbed = { [weak self] in self?.meltIntoSoundbed() ?? false }

        // Shaking the phone (UIWindow tells us) shuffles the whole library.
        NotificationCenter.default.publisher(for: .gufyDeviceShaken)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.handleShake() }
            .store(in: &bag)

        // The song changes by itself when the player moves on to the queued item.
        watchPlayer(skipFirst: false)

        // Log when a song really played to its end, and catch a song that stops short.
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                // Cover videos send this notification too: only songs of our own player count.
                guard let self = self, let item = note.object as? AVPlayerItem,
                      (self.trackedItem === item || self.player.items().contains(where: { $0 === item })) else { return }
                Log.shared.write("song played to its end")
            }
            .store(in: &bag)
        // Gap logging: a stall, a wait to play, or a failed song each leave one short line (reasons and ms only).
        NotificationCenter.default.publisher(for: .AVPlayerItemPlaybackStalled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self = self, let item = note.object as? AVPlayerItem else { return }
                let which = item === self.player.currentItem ? "current" : "other"
                let ms = Int(Date().timeIntervalSince(self.itemStartedAt) * 1000)
                Log.shared.write("stall item=\(which) playedMs=\(ms) queued=\(max(0, self.player.items().count - 1)) blendAhead=\(self.queuedBlend != nil) activeBlend=\(self.activeBlend != nil)")
            }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self = self, let item = note.object as? AVPlayerItem else { return }
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                Log.shared.write("failed to play to end current=\(item === self.player.currentItem) \(PlayerModel.describe(error))")
                guard item === self.player.currentItem else { return }
                self.handleCurrentFailure(of: item, error: error)
            }
            .store(in: &bag)

        let session = AVAudioSession.sharedInstance()
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification, object: session)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in self?.handleInterruption(note) }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification, object: session)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in self?.handleRouteChange(note) }
            .store(in: &bag)

        // Signing out (or leaving the library) stops the music and clears the song files.
        app.$phase
            .sink { [weak self] phase in
                guard let self = self else { return }
                if phase == .ready {
                    self.restoreLastSession()
                } else if self.hasSong {
                    self.stopEverything(clearFiles: phase == .signedOut)
                } else if phase == .signedOut {
                    self.snapshotStore.clear()
                }
            }
            .store(in: &bag)

        // The heart on the lock screen follows likes made anywhere in the app.
        listening?.$likes.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.publishNowPlaying() }
            .store(in: &bag)

        // When the network comes back (or changes kind) the downloads and the next song are looked at again.
        lastNetwork = app.network.state
        app.network.addListener { [weak self] in self?.networkChanged() }
    }

    // Only a real change counts (online, Wi-Fi, expensive, constrained).
    private func networkChanged() {
        let now = app.network.state
        guard now != lastNetwork else { return }
        lastNetwork = now
        startPrefetch()
        syncPreload(force: false)
        scheduleAutoMix()
    }

    // Follows the current player: a change of song, and waits to play. Called again for the new player at a hand-over
    // (then without the first value each publisher gives at once, so a swap is never mistaken for a song change).
    private func watchPlayer(skipFirst: Bool) {
        playerBag.removeAll()
        let items = player.publisher(for: \.currentItem).map { _ in () }
        let status = player.publisher(for: \.timeControlStatus)
        if skipFirst {
            items.dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.currentItemChanged() }.store(in: &playerBag)
            status.dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] value in self?.timeControlChanged(value) }.store(in: &playerBag)
        } else {
            items.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.currentItemChanged() }.store(in: &playerBag)
            status.receive(on: DispatchQueue.main)
                .sink { [weak self] value in self?.timeControlChanged(value) }.store(in: &playerBag)
        }
    }

    // Logs a wait to play (with the reason the player gives) and how long it lasted.
    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .waitingToPlayAtSpecifiedRate:
            guard isPlaying, waitingSince == nil else { return }
            waitingSince = Date()
            let reason = player.reasonForWaitingToPlay?.rawValue ?? "none"
            Log.shared.write("waiting to play reason=\(reason) queued=\(max(0, player.items().count - 1)) playedMs=\(Int(Date().timeIntervalSince(itemStartedAt) * 1000))")
        case .playing:
            if let since = waitingSince {
                Log.shared.write("waiting ended ms=\(Int(Date().timeIntervalSince(since) * 1000))")
            }
            waitingSince = nil
        default:
            waitingSince = nil
        }
    }

    // MARK: what the screens call

    // Play `tracks` starting at `index`. Shuffle and repeat stay as the user left them.
    // `shuffle` forces shuffle on or off for this queue; nil keeps it as it was.
    func play(tracks: [Track], from index: Int, shuffle: Bool? = nil) {
        guard tracks.indices.contains(index) else { return }
        let skipped = skippedByUser(movingTo: tracks[index].key)
        let wantShuffle = shuffle ?? queue.isShuffled
        var fresh = PlayQueue.start(tracks: tracks, from: index, shuffle: wantShuffle,
                                    smart: wantShuffle ? listening?.shuffleContext(for: tracks) : nil)
        fresh.repeatMode = queue.repeatMode
        rememberQueue()
        queue = fresh
        resetAutoplay()
        clearStopAfter()
        failuresInARow = 0
        noteSkipped(skipped)
        loadCurrent(play: true, reason: "tap")
    }

    // Earlier queues: keep the queue that is about to be replaced (QueueHistory drops short and repeated ones).
    func rememberQueue() {
        guard !queue.items.isEmpty else { return }
        QueueHistory.shared.record(tracks: queue.items.map { $0.track }, index: queue.index)
    }

    // Bring back an earlier queue, in the order it had, from the song that was playing.
    func playEarlier(_ entry: EarlierQueue) {
        play(tracks: entry.tracks, from: entry.index, shuffle: false)
    }

    // Listen along: the host's speed, used instead of the stored setting (which is never written). nil = the user's own.
    @Published private(set) var followedSpeed: Double?

    // The speed everything plays at right now. Ask this, not the stored setting.
    var speed: Double { followedSpeed ?? PlaybackSpeed.chosen() }

    func follow(speed new: Double?) {
        guard new != followedSpeed else { return }
        let before = speed
        followedSpeed = new
        if speed != before { speedChanged() }
    }

    // Settings > Playback > Speed or Keep pitch changed (PlaybackSpeed): apply to the playing and spare players.
    func speedChanged() {
        let speed = self.speed
        // Pitch setting on every item that is already made (the playing one, the queued ones, the spare's).
        for item in player.items() { applyPitch(to: item) }
        if let spare = armed?.spare { for item in spare.items() { applyPitch(to: item) } }
        if let spare = preparingSpare { for item in spare.items() { applyPitch(to: item) } }
        if let jump = exactJump {
            holdExactJump()
            for item in jump.spare.items() { applyPitch(to: item) }
            jump.spare.defaultRate = Float(speed)
        }
        player.defaultRate = Float(speed)
        armed?.spare.defaultRate = Float(speed)
        // Playing now: change the rate (a paused player stays paused).
        if isPlaying && player.rate > 0 { player.rate = Float(speed) }
        // Re-plan a pending hand-over: its wait and its start were worked out at the old speed.
        playbackSettingsChanged()
        // Lock screen and the Live Activity.
        publishNowPlaying()
        refreshMixCountdown()
    }

    // The pitch setting for an item: follows the speed like a record, or keeps the pitch (tempo only).
    private func applyPitch(to item: AVPlayerItem) {
        // Normal speed: leave new items on the system default, exactly as before this feature. An item already set
        // for another speed keeps its setting; at rate 1.0 it plays unchanged either way.
        if self.speed == PlaybackSpeed.normal { return }
        item.audioTimePitchAlgorithm = PlaybackSpeed.keepsPitch() ? .timeDomain : .varispeed
    }

    // Starts a player at the chosen speed.
    private func startPlaying(_ p: AVQueuePlayer) {
        p.defaultRate = Float(self.speed)
        p.play()
    }

    // Play `tracks` in a random order, starting from a random song.
    func playShuffled(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        // Smart shuffle picks the first song too; plain shuffle starts anywhere.
        let smart = listening?.shuffleContext(for: tracks)
        var start = Int.random(in: 0..<tracks.count)
        if let smart = smart {
            let entries = tracks.map { ShuffleEntry(key: $0.key, artist: $0.artist, album: $0.albumKey) }
            start = SmartShuffle.order(entries, first: nil, context: smart).first ?? start
        }
        var fresh = PlayQueue.start(tracks: tracks, from: start, shuffle: true, smart: smart)
        fresh.repeatMode = queue.repeatMode
        startFreshQueue(fresh)
    }

    // Starts a new queue (the user picked it): the same steps for every way of starting one in a ready-made order.
    func startFreshQueue(_ fresh: PlayQueue) {
        var fresh = fresh
        fresh.repeatMode = queue.repeatMode
        let skipped = fresh.current.flatMap { skippedByUser(movingTo: $0.track.key) }
        rememberQueue()
        queue = fresh
        resetAutoplay()
        clearStopAfter()
        failuresInARow = 0
        noteSkipped(skipped)
        loadCurrent(play: true, reason: "tap")
    }

    // "Original" or "192 kbps": the version of a song that plays now (shown on Now Playing).
    var qualityLabel: String {
        switch variantNow() {
        case .original: return "Original"
        case .transcode(let kbps): return "\(kbps) kbps"
        }
    }

    func play() {
        guard hasSong else { return }
        SoundbedPlayer.shared.stop()    // playing again ends the sleep soundbed
        inInterruption = false
        lastPausedAt = nil
        // The player lost the song (it failed or was dropped while the app was suspended):
        // load it again at the spot where it stopped.
        if player.currentItem == nil || player.currentItem?.status == .failed {
            loadCurrent(play: true, reason: "play", startAt: savedPosition)
            return
        }
        // Pressed play during a soft pause: cancel the pause and ease back up from where the sound is.
        let wasFadingOut = fadeOutTask != nil
        fadeOutTask?.cancel()
        fadeOutTask = nil
        activateSession()
        if !isPlaying || wasFadingOut { holdExactJump() }
        if !isPlaying || wasFadingOut { startSoundIn(wasFadingOut: wasFadingOut) }
        startPlaying(player)
        isPlaying = true
        // The extras were given up while paused: line up the next song, the prefetch and the blend again.
        if extrasFreed {
            extrasFreed = false
            syncPreload(force: true)
            startPrefetch()
            scheduleAutoMix()
        }
        scheduleHandover()
        publishNowPlaying()
    }

    // `soft: false` pauses at once (a call, headphones pulled out).
    // `fadeSeconds` overrides the Settings fade length (the sleep soundbed melts the song out over 20 s).
    func pause(soft: Bool = true, fadeSeconds: Double? = nil) {
        lastPausedAt = Date()
        disarm()
        holdExactJump()
        if fadeOutTask != nil {
            if soft { return }          // already easing out
            fadeOutTask?.cancel()
            fadeOutTask = nil
        }
        if player.currentItem != nil { savedPosition = elapsed() }
        let seconds = fadeSeconds ?? softSeconds
        if soft, seconds > 0, isPlaying, hasTap {
            // The audio tap eases the sound to silence; the player really pauses once that is done.
            SoftFadeAudio.fadeOut(seconds: seconds)
            isPlaying = false
            publishNowPlaying()
            fadeOutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(SoftFade.pauseDelay(seconds: seconds)))
                guard let self = self, !Task.isCancelled else { return }
                self.fadeOutTask = nil
                self.player.pause()
                if self.player.currentItem != nil { self.savedPosition = self.elapsed() }
                self.publishNowPlaying()
                self.freeExtrasIfInBackground()
            }
            return
        }
        player.pause()
        SoftFadeAudio.unity()
        isPlaying = false
        publishNowPlaying()
        freeExtrasIfInBackground()
    }

    // The soft fade length from Settings (0 = off).
    private var softSeconds: Double {
        return SoftFade.seconds(saved: UserDefaults.standard.object(forKey: QuickWinKeys.softFade) as? Double,
                                fallback: QuickWinKeys.softFadeDefault)
    }

    // True when the song playing has the audio tap (the soft fade lives in it).
    private var hasTap: Bool { player.currentItem?.audioMix != nil }

    // Sound comes back: eased up from silence, or at once when the fade is off or there is no tap.
    private func startSoundIn(wasFadingOut: Bool) {
        let seconds = softSeconds
        if seconds > 0, hasTap {
            SoftFadeAudio.fadeIn(seconds: seconds, fromSilence: !wasFadingOut)
        } else {
            SoftFadeAudio.unity()
        }
    }

    // Drops a pending soft pause and puts the volume back to full (a new song is loading).
    private func cancelSoftFade() {
        fadeOutTask?.cancel()
        fadeOutTask = nil
        SoftFadeAudio.unity()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func next() {
        let skipped = skippedByUser(movingTo: queue.upcoming.first?.track.key)
        guard queue.next() else { return }
        noteSkipped(skipped)
        loadCurrent(play: true, reason: "next")
    }

    // Restarts the song when it is more than 3 seconds in, else goes to the one before.
    func previous() {
        guard hasSong else { return }
        if elapsed() > 3 || !queue.previous() {
            seek(to: 0)
            return
        }
        loadCurrent(play: true, reason: "previous")
    }

    // Undo of a skip: back to the song before, however far the new one is. Does nothing when `landed` (the queue id
    // the skip went to) is not playing any more.
    func undoSkip(landed: Int) {
        guard queue.current?.id == landed, queue.previous() else { return }
        loadCurrent(play: true, reason: "undo skip")
    }

    func jump(toQueueID id: Int) {
        let skipped = skippedByUser(movingTo: queue.items.first(where: { $0.id == id })?.track.key)
        guard queue.jump(toID: id) else { return }
        noteSkipped(skipped)
        loadCurrent(play: true, reason: "tap")
    }

    func seek(to seconds: Double) {
        // The paused song was given back in the background: just remember the new spot.
        if player.currentItem == nil, hasSong, !isPlaying {
            savedPosition = max(0, seconds)
            publishNowPlaying()
            objectWillChange.send()
            return
        }
        guard player.currentItem != nil else { return }
        // A jump is already waiting for the finished file: it goes to the new spot instead.
        if let jump = exactJump {
            retargetExactJump(jump, to: max(0, seconds))
            publishNowPlaying()
            objectWillChange.send()
            return
        }
        // AutoMix: a seek past the blend's start, or back before the blend's incoming part, drops the blend.
        if let queued = queuedBlend, seconds >= queued.outgoingEnd - 0.5 {
            dropQueuedBlend(reason: "seek")
        }
        if let active = activeBlend, let item = player.currentItem,
           tokens[ObjectIdentifier(item)] == active.token, seconds < active.incomingFrom - 0.05 {
            Log.shared.write("\(activeIsGapless ? "gapless" : "automix") dropped reason=seek")
            activeBlend = nil
            loadCurrent(play: isPlaying, reason: "unblend", startAt: max(0, seconds))
            return
        }
        // A song that began while it was downloading is played without exact timing (that needs the whole file), so after
        // a jump the player can be wrong about where it is, and Karaoke and the stem mixer go by that. The file is
        // here by now: carry on from it.
        if let item = player.currentItem, loaders[ObjectIdentifier(item)] != nil,
           let track = queue.current?.track, let file = readyFile(for: track) {
            let target = max(0, seconds)
            // A blend that is lined up or being made goes with the old player: it may be asked for again afterwards.
            if queuedBlend?.gapless == false || (blendTask != nil && !blendIsGapless),
               let current = queue.current, let upcoming = upcomingForPlayer() {
                blendTried.remove("\(current.id):\(upcoming.id)")
            }
            // While it plays the file loads on a spare player, so there is no silence. (`trackedItem`: a song that
            // changed this very moment is not in the books yet.)
            if isPlaying, item === trackedItem, item.status != .failed, !isNearEnd(target) {
                startExactJump(track: track, file: file, old: item, to: target)
                publishNowPlaying()
                objectWillChange.send()
            } else {
                loadCurrent(play: isPlaying, reason: "exact", startAt: target)
            }
            return
        }
        // A lined-up blend waits until the seek is done, then plans its hand-over again from the new spot.
        disarm()
        // The blend item's own clock starts earlier than the song's clock.
        let target = WholeFrameTime.time(seconds - shownOffset)
        player.seek(to: target) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleHandover()
                self?.refreshMixCountdown()     // the blend is now a different time away
                self?.publishNowPlaying()
                self?.objectWillChange.send()   // lets the progress bar show the new spot
                self?.scheduleAutoMix()
                AppServices.stem?.positionChanged()
            }
        }
        publishNowPlaying()
    }

    func toggleShuffle() {
        let turningOn = !queue.isShuffled
        let smart = turningOn ? listening?.shuffleContext(for: queue.items.map { $0.track }) : nil
        queue.setShuffle(turningOn, smart: smart)
        queueEdited()
    }

    func cycleRepeat() {
        queue.repeatMode = queue.repeatMode.cycled
        queueEdited()
    }

    func moveUpcoming(fromOffsets source: IndexSet, toOffset destination: Int) {
        queue.moveUpcoming(fromOffsets: source, toOffset: destination)
        queueEdited()
    }

    // Puts "next up" in a new order with ONE PlayQueue.reorderUpcoming (order[i] = the current position of the song that goes to
    // position i), then does the follow-up work once: AutoMix/gapless/prefetch re-check and the snapshot save (queueEdited).
    // Returns false (and does nothing) when the order is not a permutation or changes nothing. Used by Smooth order and the party.
    @discardableResult
    func setUpcomingOrder(_ order: [Int]) -> Bool {
        guard queue.reorderUpcoming(order) else { return false }
        reorderCount += 1
        queueEdited()
        return true
    }

    func removeUpcoming(atOffsets offsets: IndexSet) {
        queue.removeUpcoming(atOffsets: offsets)
        queueEdited()
    }

    // Seconds into the current song. The progress bar asks for this only while it is on screen.
    func elapsed() -> Double {
        guard player.currentItem != nil else { return savedPosition }
        if let jump = exactJump { return jump.target }     // the jump has been made, its sound is on the way
        let seconds = player.currentTime().seconds + shownOffset
        return seconds.isFinite ? max(0, seconds) : 0
    }

    // Length of the current song in seconds (from the library listing).
    var duration: Double {
        return Double(currentTrack?.durationMs ?? 0) / 1000.0
    }

    // MARK: loading songs into the player

    // Starts the queue's current song (from the beginning unless `startAt` says otherwise).
    // `reason` goes to the log: tap, next, previous, ended, failed, retry...
    func loadCurrent(play shouldPlay: Bool, reason: String, startAt: Double = 0) {
        cancelSoftFade()
        // Offline mode (or no network): songs that are not on the phone are skipped at once.
        if shouldPlay, !skipToLocalSong() { return }
        guard let current = queue.current else { return }
        listening?.trackStarted(current.track, playing: shouldPlay, retry: reason == "retry" || reason == "unblend" || reason == "exact",
                                repeatOne: queue.repeatMode == .one)
        lastLoad = Date()
        itemStartedAt = Date()
        extrasFreed = false
        loadGeneration += 1
        waitingForRetry = false
        resetBlend()
        // When the player is already empty (the queue ran out), just insert: nothing to clear.
        if !player.items().isEmpty { player.removeAllItems() }
        // A player that came from a blend starts without waiting; a song that is not loaded yet would then stay silent.
        player.automaticallyWaitsToMinimizeStalling = true
        tokens.removeAll()
        watchers.removeAll()
        loaders.removeAll()
        forgetQueued()
        errorMessage = nil
        savedPosition = startAt

        guard let made = makeCurrentItem(for: current.track) else {
            errorMessage = "Could not find this song on the server."
            isPlaying = false
            trackedItem = nil
            Log.shared.write("song change reason=\(reason) track=\(current.track.key) no address")
            publishNowPlaying()
            return
        }
        currentHow = made.how
        player.insert(made.item, after: nil)
        trackedItem = made.item
        if startAt > 1 {
            player.seek(to: WholeFrameTime.time(startAt)) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleAutoMix()     // the jump may have passed the mark set below
                    AppServices.stem?.positionChanged()
                }
            }
        }
        if shouldPlay {
            activateSession()
            startPlaying(player)
        } else {
            player.pause()
        }
        isPlaying = shouldPlay
        Log.shared.write("song change reason=\(reason) track=\(current.track.key) from=\(made.how)")
        syncPreload(force: true)
        startPrefetch()
        publishNowPlaying()
        loadArtwork()
        scheduleAutoMix()
        tellKaraoke()
        if shouldPlay { autoplayCheck() }
    }

    // Karaoke hook: tells it which item plays now (its number), and for an AutoMix blend item where
    // the song's own audio starts. Called only when the playing item changes (no timers).
    private func tellKaraoke() {
        guard let karaoke = AppServices.karaoke else { return }
        var token: Int?
        if let item = player.currentItem { token = tokens[ObjectIdentifier(item)] }
        var offset = 0.0
        var notBefore = 0.0
        if let active = activeBlend, active.token == token {
            offset = active.offset
            notBefore = active.incomingFrom - active.offset
        }
        // The file that plays, when it is not the song's own (a blend or a gapless join with the song after it).
        let playing = activeBlend?.token == token ? activeBlend?.flat : nil
        karaoke.itemChanged(token: token, offset: offset, notBefore: notBefore, playing: playing)
        AppServices.stem?.itemChanged(token: token, offset: offset, notBefore: notBefore)
    }

    // The stem mixer's one-shot wake-up: when playback reaches `seconds` of the song's own time, the mixer
    // moves its decoded blocks on (an event like AutoMix's boundary mark, not a timer). nil removes the mark.
    private var stemMark: PlayerMark?
    func setStemMark(atSongSeconds seconds: Double?) {
        removeMark(&stemMark)
        guard let seconds = seconds, player.currentItem != nil else { return }
        let at = seconds - shownOffset
        guard at > 0 else { return }
        let time = CMTime(seconds: at, preferredTimescale: 600)
        stemMark = addMark(time) {
            Task { @MainActor in AppServices.stem?.positionChanged() }
        }
    }

    // The song after this one (for the stem mixer's masks), or nil when it is not on the phone or is this song.
    var nextSong: BlendSong? {
        guard let upcoming = queue.itemAfterEnd(), upcoming.id != queue.current?.id else { return nil }
        return blendSong(for: upcoming.track)
    }

    // True when this song can play without the server (downloaded or already cached).
    private func playsLocally(_ track: Track) -> Bool {
        return readyFile(for: track) != nil
    }

    // While only local songs can play: moves the queue to the first song that is on the phone.
    // Returns false when none can play (the queue then stays where it was, and playback stops).
    private func skipToLocalSong() -> Bool {
        guard let downloads = downloads, downloads.playsOnlyLocal, let first = queue.current else { return true }
        if playsLocally(first.track) { return true }
        let saved = queue
        var tried = 0
        // At most one pass over the queue, so repeat-all can never loop for ever.
        while let now = queue.current, tried < queue.items.count {
            if playsLocally(now.track) {
                if tried > 0 { errorMessage = nil }
                return true
            }
            Log.shared.write("song skipped reason=offline")
            tried += 1
            if !queue.next() { break }
        }
        queue = saved
        loadGeneration += 1
        waitingForRetry = false
        resetBlend()
        player.pause()
        player.removeAllItems()
        tokens.removeAll()
        watchers.removeAll()
        loaders.removeAll()
        forgetQueued()
        trackedItem = nil
        isPlaying = false
        errorMessage = "Nothing downloaded to play offline"
        publishNowPlaying()
        return false
    }

    // An item for a song file on disk. The precise-timing key makes the player place the song the way a plain
    // read of the file does, even after a seek (without it a headerless VBR MP3 landed 140 ms early).
    private func localItem(_ file: URL) -> AVPlayerItem {
        return AVPlayerItem(asset: AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
    }

    // The player item for the song to play now: its file when it is on disk, else the
    // song's one download, played while it arrives.
    private func makeCurrentItem(for track: Track) -> (item: AVPlayerItem, how: String)? {
        if let download = testDownload?(track) { return streamedItem(track, download) }
        if let file = readyFile(for: track) {
            return (register(localItem(file), song: track).item, "file")
        }
        guard let source = source(for: track, variant: variant(for: track)) else { return nil }
        guard let download = cache.startDownload(source) else {
            // The file landed just now.
            if let file = readyFile(for: track) { return (register(localItem(file), song: track).item, "file") }
            return nil
        }
        return streamedItem(track, download)
    }

    private func streamedItem(_ track: Track, _ download: SongDownload) -> (item: AVPlayerItem, how: String) {
        let loader = SongStreamLoader(download: download)
        let item = AVPlayerItem(asset: loader.makeAsset())
        loaders[ObjectIdentifier(item)] = loader
        return (register(item, song: track).item, "download")
    }

    // For tests (the demo never streams): a download for this song makes it play while it arrives, nil = its file.
    var testDownload: ((Track) -> SongDownload?)?

    // Gives the item a number and watches it for failure.
    // `presetToken`: the item already has its number and its audio mix (a blend item is prepared
    // completely before it is queued), so the equalizer is not asked again.
    private func register(_ item: AVPlayerItem, presetToken: Int? = nil, song: Track? = nil) -> (item: AVPlayerItem, token: Int) {
        // Every song item comes through here (file, download or preloaded): the equalizer
        // gives it its audio mix when it is on, and remembers it so it can be switched on later.
        if let preset = presetToken {
            tokenCounter = max(tokenCounter, preset)
        } else {
            tokenCounter += 1
            AppServices.equalizer?.attach(to: item, token: tokenCounter, track: song)
        }
        applyPitch(to: item)
        let key = ObjectIdentifier(item)
        tokens[key] = tokenCounter
        watchers[key] = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                if status == .failed, let item = item { self?.itemFailed(item) }
            }
        return (item, tokenCounter)
    }

    private func makeItem(url: URL) -> (item: AVPlayerItem, token: Int) {
        return register(localItem(url))
    }

    // Keeps "the song after this one" in the AVQueuePlayer right. The replacement item is built (and
    // given its audio mix) FIRST; only then is the old queued item removed, so the queue is never
    // empty in between. When the next file is not on disk, it is queued as a streaming item in the
    // last 30 seconds (`streamNow` is set by the mark that fires then), so the song never ends with
    // nothing lined up.
    private func syncPreload(force: Bool, streamNow: Bool = false) {
        guard player.currentItem != nil else { return }
        let upcoming = upcomingForPlayer()
        if !force {
            if let pending = pendingPreload, pending.id == upcoming?.id { return }
            if nextToken != nil, nextQueueID == upcoming?.id { return }
            // A blend is lined up for this very song: it stays (a forced sync still replaces it).
            if let blend = queuedBlend, blend.nextID == upcoming?.id { return }
        }
        clearQueuedBlend(reason: "queue")
        preloadTask?.cancel()
        preloadTask = nil
        pendingPreload = nil
        removeStreamMark()
        // The old queued item stays until the new one is in. If it is for another song, it must not
        // count as "the next song" meanwhile.
        if upcoming == nil || nextQueueID != upcoming?.id {
            nextToken = nil
            nextQueueID = nil
        }
        guard let upcoming = upcoming, !badKeys.contains(upcoming.track.key) else {
            removeQueuedExtras()
            return
        }
        let item: AVPlayerItem
        var loader: SongStreamLoader?
        if let file = readyFile(for: upcoming.track) {
            item = localItem(file)
        } else {
            let left = secondsLeftInCurrent()
            guard streamNow || AutoMixGap.shouldStreamNext(secondsLeft: left, fileReady: false,
                                                           alreadyQueued: false, hasNext: true),
                  let streamed = makeStreamItem(for: upcoming.track) else {
                // Not time yet (or no address): nothing is queued until the mark fires.
                removeQueuedExtras()
                armStreamMark()
                return
            }
            item = streamed.item
            loader = streamed.loader
            let leftMs = left.isFinite ? "\(Int(left * 1000))" : "unknown"
            Log.shared.write("next queued as stream leftMs=\(leftMs)")
        }
        if let equalizer = AppServices.equalizer, equalizer.wantsTap {
            // The audio mix goes on BEFORE the song enters the queue: giving a queued or playing item
            // its mix afterwards rebuilds its audio chain (a dropout, or silence for the next song).
            tokenCounter += 1
            let token = tokenCounter
            let wanted = upcoming.id
            let previousTrack = queue.current?.track   // for even volume: where the level comes from
            pendingPreload = (token, wanted, Date())
            preloadTask = Task { [weak self] in
                // The next song follows straight on from this one (gapless albums), so no fade-in from silence.
                await equalizer.attachAndWait(to: item, token: token, continuesPrevious: true,
                                               song: upcoming.track, previous: previousTrack)
                guard let self = self, !Task.isCancelled, self.pendingPreload?.token == token,
                      self.player.currentItem != nil else { return }
                self.installQueued(item, loader: loader, presetToken: token, id: wanted)
            }
            return
        }
        installQueued(item, loader: loader, presetToken: nil, id: upcoming.id)
    }

    // Puts the new "next song" item in the queue, THEN removes whatever else was queued after the
    // playing song. (Never the other way round: that would leave a moment with nothing lined up.)
    private func installQueued(_ item: AVPlayerItem, loader: SongStreamLoader?, presetToken: Int?, id: Int) {
        if let loader = loader {
            loaders[ObjectIdentifier(item)] = loader
            // Played while it downloads: the player must be allowed to wait for it.
            if !player.automaticallyWaitsToMinimizeStalling { player.automaticallyWaitsToMinimizeStalling = true }
        }
        let made = register(item, presetToken: presetToken)
        let oldExtras = Array(player.items().dropFirst())
        player.insert(made.item, after: player.items().last)
        for extra in oldExtras { player.remove(extra) }
        nextToken = made.token
        nextQueueID = id
        pendingPreload = nil
        tidyTokens()
    }

    // Removes everything queued after the playing song (used only when there is no replacement).
    private func removeQueuedExtras() {
        for extra in player.items().dropFirst() { player.remove(extra) }
        nextToken = nil
        nextQueueID = nil
        tidyTokens()
    }

    // Forgets the lined-up song (the player was emptied or restarted).
    private func forgetQueued() {
        nextToken = nil
        nextQueueID = nil
        pendingPreload = nil
        preloadTask?.cancel()
        preloadTask = nil
    }

    // A player item that plays the song while it downloads (same way the playing song does).
    private func makeStreamItem(for track: Track) -> (item: AVPlayerItem, loader: SongStreamLoader)? {
        guard let source = source(for: track, variant: variant(for: track)),
              let download = cache.startDownload(source) else { return nil }
        let loader = SongStreamLoader(download: download)
        let item = AVPlayerItem(asset: loader.makeAsset())
        applyPitch(to: item)
        return (item, loader)
    }

    // Seconds the playing song has left (infinite when its length is not known).
    private func secondsLeftInCurrent() -> Double {
        let total = Double(queue.current?.track.durationMs ?? 0) / 1000.0
        return total > 0 ? max(0, total - elapsed()) : .infinity
    }

    private func removeStreamMark() {
        removeMark(&streamBoundary)
    }

    // One mark (no timer): when the song has 30 seconds left and the next file is still not on
    // disk, the next song is queued as a streaming item.
    private func armStreamMark() {
        removeStreamMark()
        guard let item = player.currentItem else { return }
        var duration = item.duration.seconds
        if !duration.isFinite || duration <= 0 { duration = Double(queue.current?.track.durationMs ?? 0) / 1000.0 }
        let at = duration - AutoMixGap.streamLeadSeconds
        guard at > item.currentTime().seconds + 0.5 else { return }
        let mark = CMTime(seconds: at, preferredTimescale: 600)
        streamBoundary = addMark(mark) { [weak self] in
            Task { @MainActor in
                self?.removeStreamMark()
                self?.syncPreload(force: false, streamNow: true)
            }
        }
    }

    // A one-shot time mark and the player it was added to (it must be removed from that same player).
    private struct PlayerMark {
        let token: Any
        let player: AVPlayer
    }

    private func addMark(_ time: CMTime, _ handler: @escaping @Sendable () -> Void) -> PlayerMark {
        let token = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time)], queue: .main, using: handler)
        return PlayerMark(token: token, player: player)
    }

    private func removeMark(_ mark: inout PlayerMark?) {
        if let held = mark { held.player.removeTimeObserver(held.token) }
        mark = nil
    }

    private func tidyTokens() {
        var alive = Set(player.items().map { ObjectIdentifier($0) })
        // The blend waiting on the spare player is not "queued" in `player`, but it is still ours.
        for spare in [armed?.spare, preparingSpare].compactMap({ $0 }) {
            alive.formUnion(spare.items().map { ObjectIdentifier($0) })
        }
        if let item = exactJump?.item { alive.insert(ObjectIdentifier(item)) }
        tokens = tokens.filter { alive.contains($0.key) }
        watchers = watchers.filter { alive.contains($0.key) }
        loaders = loaders.filter { alive.contains($0.key) }
        handledFailures = handledFailures.intersection(alive)
    }

    // The queue changed (shuffle, repeat, moved or removed songs).
    private func queueEdited() {
        cancelBlendWork()
        syncPreload(force: true)
        startPrefetch()
        publishNowPlaying()
        scheduleAutoMix()
        autoplayCheck()     // an edit may have made the playing song the last one
    }

    // A Playback setting changed (Gapless playback, Skip silence, Songs kept ready): plan the coming songs again.
    func playbackSettingsChanged() {
        queueEdited()
    }

    // The AVQueuePlayer moved to another song, or ran out of songs.
    private func currentItemChanged() {
        if waitingForRetry { return }
        if let jump = exactJump {
            // The old song only plays on until the swap. If it is gone (it failed), load the file at the new spot.
            if player.currentItem !== jump.old { giveUpExactJump(reason: "old song gone") }
            return
        }
        let old = trackedItem
        let handoffStart = Date()
        itemStartedAt = handoffStart
        trackedItem = player.currentItem
        // The player moves on by itself both when a song ends AND when it fails. Tell them apart.
        guard let item = player.currentItem else {
            if let old = old, old.status == .failed {
                handleCurrentFailure(of: old, error: nil)
            } else {
                queueRanOut()
            }
            return
        }
        guard old !== item else { return }
        guard let token = tokens[ObjectIdentifier(item)], token == nextToken else { return }
        let wasBlend = queuedBlend?.token == token
        let wasGapless = queuedBlend?.gapless == true
        let finishedGaplessFiles = activeIsGapless ? (activeBlend?.files ?? []) : []
        gaplessTried.removeAll()
        if let old = old, old.status == .failed {
            // The song failed and the player jumped to the queued one. Do not just carry on.
            handleCurrentFailure(of: old, error: nil)
            return
        }
        // The queued song started because the last one really ended: the queue moves on too.
        listening?.trackFinished(ended: true)
        queue.advanceAfterEnd()
        forgetQueued()
        cancelBlendWork()
        clearMixNow()
        resetNextMixStyle()      // "Next mix style" was for the blend that has just played (or been dropped)
        if wasBlend, let queued = queuedBlend {
            activeBlend = (queued.token, queued.offset, queued.incomingFrom, queued.files, queued.flat)
            queuedBlend = nil
            activeIsGapless = queued.gapless
            if queued.gapless {
                // A gapless join is an ordinary song change for the UI: no blend window.
                blendWindow = nil
                Log.shared.write("gapless played")
            } else {
                if let now = queue.current {
                    blendWindow = EdgeBlendWindow(start: Date(), duration: PlaybackSpeed.wallSeconds(queued.blendSeconds - queued.joinedAt, speed: self.speed), incomingKey: now.track.key)
                }
                Log.shared.write("automix played")
            }
        } else {
            activeBlend = nil
            activeIsGapless = false
        }
        removeFinishedGaplessFiles(finishedGaplessFiles)
        failuresInARow = 0
        currentHow = "file"
        savedPosition = 0
        tidyTokens()
        if let now = queue.current {
            Log.shared.write("song change reason=ended track=\(now.track.key) from=file")
            listening?.trackStarted(now.track, playing: true, retry: false, repeatOne: queue.repeatMode == .one)
        }
        tellKaraoke()
        autoplayCheck()
        if wasBlend {
            // The handoff into a blend: keep the main thread light right now. The queue top-up,
            // the lock screen update and the cover work follow a moment later.
            let changedAt = Date()
            Log.shared.write("\(wasGapless ? "gapless" : "automix") item change ms=\(Int(Date().timeIntervalSince(handoffStart) * 1000))")
            scheduleAutoMix()
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard let self = self, self.player.currentItem === item else { return }
                self.syncPreload(force: false)
                self.startPrefetch()
                self.publishNowPlaying()
                self.loadArtwork()
                Log.shared.write("\(wasGapless ? "gapless" : "automix") follow-up ms=\(Int(Date().timeIntervalSince(changedAt) * 1000))")
            }
            return
        }
        syncPreload(force: false)
        startPrefetch()
        publishNowPlaying()
        loadArtwork()
        scheduleAutoMix()
    }

    // The flat file of a finished gapless song is not needed any more: remove it a moment later (the old player
    // may still hold it for an instant), so at most the playing one and the next one stay on disk.
    private func removeFinishedGaplessFiles(_ files: [URL]) {
        guard !files.isEmpty else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self = self else { return }
            let keep = Set(self.queuedBlend?.files ?? []).union(self.activeBlend?.files ?? [])
            for url in files where !keep.contains(url) { try? FileManager.default.removeItem(at: url) }
        }
    }

    // Nothing left in the player. Either the last song finished, or the next song was not
    // on disk in time (then it is played while it downloads).
    private func queueRanOut() {
        guard isPlaying, hasSong else { return }
        // Say why nothing was lined up (reasons and ms only, no names).
        let wanted = upcomingForPlayer()
        let cause = AutoMixGap.ranOutCause(
            hasUpcoming: wanted != nil,
            badItem: wanted.map { badKeys.contains($0.track.key) } ?? false,
            fileReady: wanted.map { readyFile(for: $0.track) != nil } ?? false,
            attachPending: pendingPreload != nil,
            blendDropped: lastBlendDrop.map { Date().timeIntervalSince($0) < 120 } ?? false)
        let pendingMs = pendingPreload.map { Int(Date().timeIntervalSince($0.since) * 1000) } ?? 0
        Log.shared.write("queue ran out cause=\(cause) itemMs=\(Int(Date().timeIntervalSince(itemStartedAt) * 1000)) pendingMs=\(pendingMs)")
        listening?.trackFinished(ended: true)
        if let upcoming = queue.itemAfterEnd() {
            // "Stop after": the next song is made ready but stays paused.
            let stop = StopAfterRules.shouldStop(mode: stopAfter, currentAlbum: queue.current?.track.albumKey,
                                                 nextAlbum: upcoming.track.albumKey)
            queue.advanceAfterEnd()
            if stop {
                Log.shared.write("stop after reached")
                clearStopAfter()
                loadCurrent(play: false, reason: "stopAfter")
            } else {
                loadCurrent(play: true, reason: "ended")
            }
        } else {
            // The queue is finished: show the last song, stopped at the start.
            Log.shared.write("queue finished")
            // Autoplay: nothing was lined up (the pick was late, or the setting was off until now): pick now and
            // play it as soon as it is ready. A stop point (sleep timer, stop after) means stop.
            let keepGoing = AutoplaySetting.isOn && stopAfter == nil
            clearStopAfter()
            loadCurrent(play: false, reason: "finished")
            if keepGoing, let finished = queue.current {
                queueFinishedID = finished.id
                if autoplayHandledID != finished.id { autoplayCheck() }
            }
        }
    }

    // MARK: Autoplay and habits (the picking itself is in PlayerModel+Autoplay.swift)

    // A new queue replaced the old one: the places are numbered again from 0, so forget what Autoplay knew.
    private func resetAutoplay() {
        autoplayItemIDs = []
        autoplayHandledID = nil
        queueFinishedID = nil
    }

    // The key of the playing song when the user is about to move on by hand and that counts as a skip
    // (see HabitRules.isSkip). `newKey` is the song moved to: moving to the same song is not a skip.
    // Songs that have not started (a finished queue, nothing played yet) never count.
    private func skippedByUser(movingTo newKey: String?) -> String? {
        guard let track = currentTrack, track.key != newKey else { return nil }
        let played = elapsed()
        guard played > 0, HabitRules.isSkip(played: played, duration: duration, byUser: true) else { return nil }
        return track.key
    }

    private func noteSkipped(_ key: String?) {
        guard let key = key else { return }
        listening?.habits.noteSkip(key)
    }

    // Autoplay found a song for the queue place `id`. Added at the end, so the normal prefetch and gapless join
    // take it. When the queue already ran out while it was being picked, it plays right away.
    // False when the queue changed meanwhile and the song was not used.
    @discardableResult
    func autoplayAdd(_ track: Track, after id: Int) -> Bool {
        guard AutoplaySetting.isOn, queue.current?.id == id, queue.itemAfterEnd() == nil else { return false }
        if queueFinishedID == id, !isPlaying {
            queueFinishedID = nil
            let ids = queue.append([track])
            autoplayItemIDs.formUnion(ids)
            _ = queue.next()
            loadCurrent(play: true, reason: "autoplay")
            return true
        }
        let ids = addToQueue([track], next: false)
        autoplayItemIDs.formUnion(ids)
        let alive = Set(queue.items.map { $0.id })
        autoplayItemIDs.formIntersection(alive)
        return true
    }

    // MARK: stop after, sleep timer, adding to the queue

    // What the player should line up after this song: nothing when the stop point is right here.
    private func upcomingForPlayer() -> QueueItem? {
        guard let upcoming = queue.itemAfterEnd() else { return nil }
        let stop = StopAfterRules.shouldStop(mode: stopAfter, currentAlbum: queue.current?.track.albumKey,
                                             nextAlbum: upcoming.track.albumKey)
        return stop ? nil : upcoming
    }

    private func stopAfterDidSet(_ old: StopAfter?) {
        if stopAfter == nil { sleepTimer.songEndWaitOver() }
        guard !quietStopClear, old != stopAfter, hasSong else { return }
        // The song after this one may now have to wait (or may be allowed again).
        queueEdited()
    }

    // Clears the stop point without touching the player (it fired, or a new queue started).
    func clearStopAfter() {
        guard stopAfter != nil else { return }
        quietStopClear = true
        stopAfter = nil
        quietStopClear = false
    }

    // The sleep timer's time is up: let the song that is playing finish, then stop.
    private func armSleepStop() -> Bool {
        guard hasSong, isPlaying else { return false }
        stopAfter = .thisSong
        return true
    }

    // Sleep soundbed: start it and ease the song out over its fade-in time, then the player pauses as usual.
    private func meltIntoSoundbed() -> Bool {
        guard hasSong, isPlaying else { return false }
        SoundbedPlayer.shared.startFromSettings()
        pause(soft: true, fadeSeconds: SoundbedMath.fadeInSeconds)
        return true
    }

    private func disarmSleepStop() {
        if stopAfter == .thisSong { stopAfter = nil }
    }

    // Adds songs after the current one (`next`) or at the end. With nothing loaded they start playing.
    @discardableResult
    func addToQueue(_ tracks: [Track], next: Bool) -> [Int] {
        guard !tracks.isEmpty else { return [] }
        guard hasSong else {
            play(tracks: tracks, from: 0)
            return queue.items.map { $0.id }
        }
        let before = queue.itemAfterEnd()?.id
        let ids = next ? queue.insertNext(tracks) : queue.append(tracks)
        queueChangedByAdding(upcomingBefore: before)
        return ids
    }

    // Takes places out of the queue again (never the song playing).
    func removeQueuePlaces(ids: [Int]) {
        let before = queue.itemAfterEnd()?.id
        guard queue.remove(ids: ids) > 0 else { return }
        queueChangedByAdding(upcomingBefore: before)
    }

    // The song lined up after this one only needs fixing when it is a different one now.
    private func queueChangedByAdding(upcomingBefore: Int?) {
        if upcomingForPlayer()?.id != nextQueueID || queue.itemAfterEnd()?.id != upcomingBefore {
            queueEdited()
        } else {
            startPrefetch()
            publishNowPlaying()
        }
    }

    // Shake to shuffle: the whole library, smart-shuffled (the same path as the Shuffle all intent).
    private func handleShake() {
        let active = UIApplication.shared.applicationState == .active
        let enabled = UserDefaults.standard.object(forKey: QuickWinKeys.shakeShuffle) as? Bool ?? true
        let now = Date()
        guard app.phase == .ready, ShakeRules.shouldShuffle(enabled: enabled, appActive: active,
                                                            lastShake: lastShake, now: now) else { return }
        let tracks = app.index.tracks
        guard !tracks.isEmpty else { return }
        lastShake = now
        Haptics.lightTap()
        Log.shared.write("shake shuffle")
        playShuffled(tracks: tracks)
    }

    private func itemFailed(_ item: AVPlayerItem) {
        if item === player.currentItem {
            handleCurrentFailure(of: item, error: item.error)
            return
        }
        // The blend waiting on the spare player would not play: forget it. The song itself is fine and its plain
        // next song is still queued.
        if let token = tokens[ObjectIdentifier(item)], queuedBlend?.token == token {
            Log.shared.write("\(queuedBlend?.gapless == true ? "gapless" : "automix") dropped reason=failed")
            clearQueuedBlend(reason: nil)
            return
        }
        // A queued song failed before its turn: take it out so the player cannot jump onto it.
        guard let token = tokens[ObjectIdentifier(item)], token == nextToken else { return }
        Log.shared.write("queued song failed \(PlayerModel.describe(item.error))")
        if let key = queue.itemAfterEnd()?.track.key { badKeys.insert(key) }
        player.remove(item)
        forgetQueued()
        tidyTokens()
    }

    // The song playing now failed. Log it, try once more (from the cached file, or as the
    // smaller version when the original will not play), then skip.
    private func handleCurrentFailure(of item: AVPlayerItem, error: Error?) {
        // The finished file is about to take over anyway.
        if exactJump != nil { giveUpExactJump(reason: "old song failed"); return }
        guard handledFailures.insert(ObjectIdentifier(item)).inserted else { return }
        guard let current = queue.current else { return }
        let track = current.track
        let downloadError = loaders[ObjectIdentifier(item)]?.downloadError
        Log.shared.write("song failed track=\(track.key) from=\(currentHow) \(PlayerModel.describe(error ?? item.error))"
                         + " download: \(PlayerModel.describe(downloadError))")
        Log.shared.write("song info container=\(track.container) codec=\(track.codec) bitrate=\(track.bitrate ?? 0)"
                         + " ext=\(PlaybackSource.fileExtension(for: track)) variant=\(variant(for: track).tag)"
                         + " partChars=\(PlayerModel.partLooksPlain(track.part) ? "plain" : "special")")
        let resumeAt = elapsed(of: item)
        let wasPlaying = isPlaying

        // Stop whatever the player moved on to (it may already be playing the next song).
        waitingForRetry = true
        resetBlend()
        player.pause()
        player.removeAllItems()
        tokens.removeAll()
        watchers.removeAll()
        loaders.removeAll()
        forgetQueued()
        trackedItem = nil
        savedPosition = resumeAt

        guard retriedQueueID != current.id else {
            skipFailedSong()
            return
        }
        retriedQueueID = current.id

        // An original that got an HTTP error, or would not play, falls back to the smaller
        // version once. A dropped connection is not the file's fault: try the same one again.
        let wasFile = currentHow == "file"
        let lostConnection = downloadError is URLError
        if wasFile {
            // A file that would not play is probably broken: delete it so it is fetched again.
            for kind in [PlaybackVariant.original, variantNow()] {
                if let found = source(for: track, variant: kind) { cache.removeFile(for: found) }
            }
        }
        if variant(for: track) == .original && !lostConnection {
            smallOnly.insert(track.key)
            Log.shared.write("track=\(track.key) original did not work, falling back to the smaller version")
        } else {
            Log.shared.write("retrying track=\(track.key) once")
        }
        loadGeneration += 1
        let generation = loadGeneration
        Task { [weak self] in
            guard let self = self else { return }
            do {
                guard let wanted = self.source(for: track, variant: self.variant(for: track)) else {
                    throw PlexError("no address")
                }
                _ = try await self.fetchWithRetry(wanted)
            } catch {
                guard generation == self.loadGeneration else { return }
                Log.shared.write("retry download failed \(PlayerModel.describe(error))")
                self.skipFailedSong()
                return
            }
            guard generation == self.loadGeneration, self.queue.current?.id == current.id else { return }
            self.loadCurrent(play: wasPlaying, reason: "retry", startAt: resumeAt)
        }
    }

    // Downloads a song; a dropped connection ("network connection lost") is tried once more.
    private func fetchWithRetry(_ source: PlaybackSource) async throws -> URL {
        do {
            return try await cache.fetch(source)
        } catch let error as URLError where error.code == .networkConnectionLost {
            Log.shared.write("song download lost the connection, trying once more")
            return try await cache.fetch(source)
        }
    }

    // Gives up on the current song: skips to the next one and says so (never in a long row
    // of failures, and not in the fake demo).
    private func skipFailedSong() {
        waitingForRetry = false
        failuresInARow += 1
        if !app.isFake, failuresInARow < 3, queue.next() {
            loadCurrent(play: true, reason: "failed")
            errorMessage = "Could not play the last song, skipped it."
        } else {
            errorMessage = "Could not play this song."
            isPlaying = false
            publishNowPlaying()
        }
    }

    private func elapsed(of item: AVPlayerItem) -> Double {
        let seconds = item.currentTime().seconds + offset(of: item)
        return seconds.isFinite ? max(0, seconds) : 0
    }

    // "domain=... code=... status=... underlying=..." for the log (never any address or token).
    nonisolated static func describe(_ error: Error?) -> String {
        guard let error = error else { return "error=none" }
        if let plex = error as? PlexError {
            return "http status=\(plex.status ?? 0)"
        }
        let info = error as NSError
        var text = "domain=\(info.domain) code=\(info.code)"
        if let inner = info.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " underlying=\(inner.domain) \(inner.code)"
        }
        return text
    }

    // True when the file path has only plain URL characters (nothing that needs escaping).
    nonisolated static func partLooksPlain(_ part: String) -> Bool {
        return part.filter { $0 != "%" }.rangeOfCharacter(from: CharacterSet.urlPathAllowed.inverted) == nil
    }

    // MARK: files and addresses

    private func variantNow() -> PlaybackVariant {
        return PlaybackQuality.saved().variant(on: app.network.state)
    }

    // The version to use for one song: a 320 kbps version when its original would not play.
    private func variant(for track: Track) -> PlaybackVariant {
        if smallOnly.contains(track.key) { return .transcode(kbps: PlaybackQuality.highKbps) }
        return variantNow()
    }

    private func source(for track: Track, variant: PlaybackVariant) -> PlaybackSource? {
        guard let server = app.server else { return nil }
        return PlaybackSource.make(server: server, track: track, variant: variant, clientID: app.plexClientID)
    }

    // The song's file when it is on disk. An original file is good whatever the quality
    // setting is now; the smaller version only counts when it is what we want.
    func readyFile(for track: Track) -> URL? {   // Batch 9d: moments read the song's local file
        // A downloaded file always comes first (no prefetch is needed for it).
        if let saved = downloads?.store.file(forTrack: track.key) { return saved }
        if app.isFake { return FakeTone.file(for: track, in: fakeFolder) }
        if !smallOnly.contains(track.key),
           let original = source(for: track, variant: .original),
           let file = cache.existingFile(for: original) {
            return file
        }
        let wanted = variant(for: track)
        if wanted != .original, let small = source(for: track, variant: wanted),
           let file = cache.existingFile(for: small) {
            return file
        }
        return nil
    }

    // Downloads the current song and the next two, one after the other, in that priority
    // (short bursts, then the radio sleeps). The current song is usually already downloading
    // (it is playing from that download), so it is not asked for twice.
    private func startPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        guard !app.isFake, app.network.state.isOnline, downloads?.playsOnlyLocal != true else { return }
        let count = songsAheadCount()
        let tracks = [currentTrack].compactMap { $0 } + queue.songsToFetch(count: count)
        let wanted = Set(tracks.compactMap { source(for: $0, variant: variant(for: $0))?.cacheKey })
        cache.cancelDownloads(keeping: wanted)
        guard !tracks.isEmpty else { return }
        cache.limit = SongsAhead.cacheLimit(count: count)
        prefetchTask = Task { [weak self] in
            // The cache size now; kept up to date after each download.
            var cacheBytes = self?.cache.trim(protecting: self?.protectedKeys() ?? []) ?? 0
            for (position, track) in tracks.enumerated() {
                guard let self = self, !Task.isCancelled else { return }
                if self.readyFile(for: track) != nil { continue }
                guard let source = self.source(for: track, variant: self.variant(for: track)) else { continue }
                // Songs far ahead are only fetched while there is room (the first few always are).
                let limit = self.cache.limit
                if !SongsAhead.mayFetch(position: position, cacheBytes: cacheBytes, limit: limit, freeBytes: self.freeBytes()) {
                    Log.shared.write("prefetch stopped reason=\(SongsAhead.stopReason(cacheBytes: cacheBytes, limit: limit))")
                    return
                }
                do {
                    _ = try await self.fetchWithRetry(source)
                } catch {
                    if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
                    Log.shared.write("song download failed track=\(track.key) \(PlayerModel.describe(error))")
                    continue
                }
                if Task.isCancelled { return }
                self.syncPreload(force: false)
                self.scheduleAutoMix()
                cacheBytes = self.cache.trim(protecting: self.protectedKeys())
            }
        }
    }

    // How many songs after the current one are kept downloaded ("Songs kept ready").
    private func songsAheadCount() -> Int {
        return SongsAhead.count(stored: UserDefaults.standard.object(forKey: SongsAhead.key) as? Int,
                                constrained: app.network.state.isConstrained)
    }

    // Free space for important use on the phone, or "plenty" when it cannot be read.
    private func freeBytes() -> Int64 {
        guard let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return Int64.max }
        return free
    }

    // Storage page: the song cache, and the cache names to keep when clearing it (the playing song and the next
    // ready one). The caller deletes off the main thread with `songCache.clear(protecting:)`.
    var songCache: SongCache { cache }

    func songCacheKeysToKeep() -> Set<String> {
        var keys = Set<String>()
        let tracks = [currentTrack].compactMap { $0 } + queue.songsToFetch(count: 1)
        for track in tracks {
            for kind in [PlaybackVariant.original, self.variant(for: track)] {
                if let found = source(for: track, variant: kind) { keys.insert(found.cacheKey) }
            }
        }
        return keys
    }

    // Cache names of the song playing and the next ones (never deleted to make room).
    private func protectedKeys() -> Set<String> {
        var keys = Set<String>()
        let tracks = [currentTrack].compactMap { $0 } + queue.songsToFetch(count: songsAheadCount())
        for track in tracks {
            for kind in [PlaybackVariant.original, self.variant(for: track)] {
                if let found = source(for: track, variant: kind) { keys.insert(found.cacheKey) }
            }
        }
        return keys
    }

    // The tests end with this: no song stays loaded, so its audio tap cannot run on into the next test.
    func stopAndEmpty() { stopEverything(clearFiles: false) }

    private func stopEverything(clearFiles: Bool) {
        listening?.trackFinished(ended: false)
        cancelSoftFade()
        clearStopAfter()
        sleepTimer.cancel()
        prefetchTask?.cancel()
        prefetchTask = nil
        resetBlend()
        removeStreamMark()
        blendTried.removeAll()
        player.pause()
        player.removeAllItems()
        tokens.removeAll()
        watchers.removeAll()
        loaders.removeAll()
        trackedItem = nil
        tellKaraoke()
        waitingForRetry = false
        loadGeneration += 1
        smallOnly.removeAll()
        badKeys.removeAll()
        savedPosition = 0
        forgetQueued()
        queue = PlayQueue()
        resetAutoplay()
        isPlaying = false
        errorMessage = nil
        artwork = nil
        animatedArtwork = [:]
        artworkKey = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        snapshotStore.clear()
        lastSnapshotSignature = ""
        WidgetSync.shared.stopped()
        cache.cancelDownloads(keeping: [])
        if clearFiles { cache.clear() }
    }

    // MARK: AutoMix (DJ-style blends between songs)
    //
    // How it works: shortly before a song ends, a blend (a short mix of the end of this song and the
    // start of the next) is made by the Gufy server. The song is told to stop early (at the blend's
    // start), and the item queued after it is replaced by one that holds the blend and then the rest of
    // the next song. The player moves on by itself, so nothing runs on a timer. A mark on the song
    // ("150 seconds left") wakes this up; everything else waits for the server's own long waits.
    // Logs never hold a song name, a hash or an address.

    // Add this to an item's time to get the song's own time (zero for a normal item).
    private var shownOffset: Double {
        guard let item = player.currentItem else { return 0 }
        return offset(of: item)
    }

    private func offset(of item: AVPlayerItem) -> Double {
        if let active = activeBlend, tokens[ObjectIdentifier(item)] == active.token { return active.offset }
        return 0
    }

    // A setting (AutoMix, gapless, longer blends) changed: forget old tries and look again.
    private func automixSettingsChanged() {
        blendTried.removeAll()
        cancelBlendWork()
        if queuedBlend != nil { dropQueuedBlend(reason: "settings") }
        scheduleAutoMix()
    }

    private func removeBlendBoundary() {
        removeMark(&blendBoundary)
    }

    // Stops a blend that is being made, and the wait for the window.
    private func cancelBlendWork() {
        blendRun += 1
        blendTask?.cancel()
        blendTask = nil
        removeBlendBoundary()
        removeMark(&gaplessMark)
    }

    // Undoes a blend that is lined up: the outgoing song plays to its own end again.
    // The blend item itself is removed by the next syncPreload.
    private func clearQueuedBlend(reason: String?) {
        guard queuedBlend != nil else { return }
        let droppedTag = queuedBlend?.gapless == true ? "gapless" : "automix"
        queuedBlend = nil
        // Take the blend off its spare player. The playing song was never changed, so it just carries on.
        if let state = armed {
            state.task?.cancel()
            armed = nil
            discardSpare(state.spare)
            player.volume = 1
        }
        lastBlendDrop = Date()
        if let reason = reason { Log.shared.write("\(droppedTag) dropped reason=\(reason)") }
    }

    // Tells the old-file clean-up which blend files are still needed (playing, lined up or being built).
    private func refreshBlendGuard() {
        var urls = Set(blendInFlight)
        if let queued = queuedBlend { urls.formUnion(queued.files) }
        if let active = activeBlend { urls.formUnion(active.files) }
        BlendFileGuard.set(urls)
    }

    // Drops the lined-up blend. The plain next song is normally still queued behind the playing one and stays as it
    // is: replacing it in the last seconds of a song can freeze the song that is playing.
    private func dropQueuedBlend(reason: String) {
        clearQueuedBlend(reason: reason)
        syncPreload(force: false)
    }

    private func resetBlend() {
        cancelExactJump()
        cancelBlendWork()
        clearMixNow()
        resetNextMixStyle()
        clearQueuedBlend(reason: "reload")
        activeBlend = nil
    }

    // The song as the blend maker needs it, or nil while its file is not on disk yet.
    private func blendSong(for track: Track) -> BlendSong? {
        guard let file = readyFile(for: track) else { return nil }
        let seconds = Double(track.durationMs ?? 0) / 1000.0
        if app.isFake {
            return BlendSong(identity: track.key, file: file, isOriginal: true, duration: seconds)
        }
        let original = source(for: track, variant: .original)
        var isOriginal = false
        if let original = original, let found = cache.existingFile(for: original), found == file {
            isOriginal = true
        }
        // A downloaded Original counts too; a smaller download does not (hashing a transcode would be wrong).
        if !isOriginal, let store = downloads?.store, store.file(forTrack: track.key) == file,
           store.isOriginal(forTrack: track.key) {
            isOriginal = true
        }
        return BlendSong(identity: original?.cacheKey ?? track.key, file: file,
                         isOriginal: isOriginal, duration: seconds, filePath: app.fileFinder(for: track))
    }

    // Decides whether to ask for a blend now, later (a mark on the song), or not at all.
    private func scheduleAutoMix(windowReached: Bool = false) {
        removeBlendBoundary()
        guard exactJump == nil else { return }      // planned after the swap, on the new player
        scheduleGapless()
        guard let automix = automix else { return }
        guard blendTask == nil, queuedBlend == nil, !waitingForRetry else { return }
        guard player.currentItem != nil, let current = queue.current,
              let upcoming = upcomingForPlayer() else { return }
        // "Mix into this now" waits for the song it was asked for; if that is no longer the next song it is forgotten.
        if let waiting = mixNow, waiting.queueID != upcoming.id { clearMixNow() }
        let mixingNow = mixNow != nil
        if let reason = AutoMixRules.skipReason(out: current.track, incoming: upcoming.track,
                                                repeatOne: queue.repeatMode == .one,
                                                gapless: automix.gapless, enabled: automix.enabled) {
            if mixingNow { mixNowFallback(reason: reason); return }
            let memo = "\(current.id):\(upcoming.id):\(reason)"
            if reason != "off", memo != blendLoggedSkip {
                blendLoggedSkip = memo
                Log.shared.write("automix skipped reason=\(reason)")
            }
            return
        }
        if let reason = automix.blockReason(network: app.network.state) {
            if mixingNow { mixNowFallback(reason: reason); return }
            let memo = "\(current.id):\(upcoming.id):\(reason)"
            if memo != blendLoggedSkip {
                blendLoggedSkip = memo
                Log.shared.write("automix skipped reason=\(reason)")
            }
            return
        }
        // Start the server analysing both songs now, long before the blend is asked for.
        // Repeats are cheap: the maker sends each song once.
        automix.warm([blendSong(for: current.track), blendSong(for: upcoming.track)].compactMap { $0 },
                     network: app.network.state)
        let pair = "\(current.id):\(upcoming.id)"
        if mixingNow { blendTried.remove(pair) }       // asked for by the person: try again
        guard !blendTried.contains(pair) else { return }
        let total = Double(current.track.durationMs ?? 0) / 1000.0
        // Ask a little BEFORE the window opens, so the blend is queued well before the splice.
        // "Mix into this now" skips the window altogether.
        if windowReached || mixingNow || AutoMixGap.shouldAsk(position: elapsed(), duration: total, window: automix.window) {
            beginBlend(out: current, incoming: upcoming, pair: pair)
            return
        }
        // Not yet: wake up at the ask point (in the item's own time). The length comes from the library: a song
        // that was just tapped or skipped to does not know its own length yet, and nothing would ask again later.
        let at = max(0.1, AutoMixGap.askAt(duration: total, window: automix.window) - shownOffset)
        let mark = CMTime(seconds: at, preferredTimescale: 600)
        blendBoundary = addMark(mark) { [weak self] in
            Task { @MainActor in self?.scheduleAutoMix(windowReached: true) }
        }
    }

    // MARK: Next mix style, "Mix into this now", and the island countdown

    // The one-off style goes back to Default. Quietly: nothing is asked again.
    private func resetNextMixStyle() {
        blendAsked = false
        blendAskedStyle = nil
        if let automix = automix, automix.nextMixStyle != nil { automix.nextMixStyle = nil }
    }

    // The person picked another "Next mix style". A blend already asked for (or lined up) under a different
    // style is dropped and asked again, the same way as when an AutoMix setting changes.
    private func nextMixStyleChanged(to style: AutoMixStyle?) {
        guard blendAsked, style != blendAskedStyle else { return }
        Log.shared.write("automix next style changed, asking again")
        blendAsked = false
        automixSettingsChanged()
    }

    // True when "Mix into this now" may be offered: AutoMix is on, a song is playing and the network rules allow a blend.
    var canMixIntoNow: Bool {
        guard let automix = automix, automix.enabled, hasSong, isPlaying else { return false }
        return automix.blockReason(network: app.network.state) == nil
    }

    // "Mix into this now": the song becomes the next one, is fetched now, and a blend is asked for at once
    // (no 150 s wait; it may start 12 s from now). If no blend is lined up within 25 s, or it cannot be made,
    // the player simply skips to that song with the normal change.
    func mixIntoNow(_ track: Track) {
        guard canMixIntoNow, let current = queue.current else {
            QueueActions.playNext(track, player: self)
            return
        }
        // The song goes next; adding it already starts fetching it (the usual prefetch).
        let ids = playNext([track])
        guard let id = ids.first else { return }
        Log.shared.write("automix now ask")
        clearMixNow()
        let total = Double(current.track.durationMs ?? 0) / 1000.0
        let reason = MixNowRules.fallbackReason(position: elapsed(), outgoingDuration: total,
                                                incomingDuration: Double(track.durationMs ?? 0) / 1000.0,
                                                repeatOne: queue.repeatMode == .one)
        mixNow = (id, Date())
        if let reason = reason {
            mixNowFallback(reason: reason)
            return
        }
        mixNowWaiting = true
        // One wait for the deadline (not polling): if no blend is lined up by then, skip to the song.
        mixNowTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(MixNowRules.waitSeconds))
            guard !Task.isCancelled else { return }
            self?.mixNowFallback(reason: "no blend in time")
        }
        // Whatever was being made for the old next song is not wanted; ask for the new pair at once.
        cancelBlendWork()
        if queuedBlend != nil { dropQueuedBlend(reason: "mix now") }
        scheduleAutoMix(windowReached: true)
    }

    private func clearMixNow() {
        mixNow = nil
        mixNowTask?.cancel()
        mixNowTask = nil
        if mixNowWaiting { mixNowWaiting = false }
    }

    // The blend for "Mix into this now" is lined up.
    private func mixNowLinedUp() {
        guard mixNow != nil else { return }
        Log.shared.write("automix now ready")
        clearMixNow()
    }

    // No blend: skip to the song the person asked for, with the normal gapless or crossfade change.
    private func mixNowFallback(reason: String) {
        guard let waiting = mixNow else { return }
        clearMixNow()
        Log.shared.write("automix now fallback reason=\(reason)")
        cancelBlendWork()
        jump(toQueueID: waiting.queueID)
    }

    // Where the lined-up AutoMix blend starts, in seconds of the song playing now (nil = none lined up).
    var plannedMixSeconds: Double? {
        guard let queued = queuedBlend, !queued.gapless else { return nil }
        return queued.outgoingEnd
    }

    // Tells the lock screen / Dynamic Island when the lined-up blend starts. Called only when something
    // changes (lined up, dropped, started, pause/resume, seek); the system counts down by itself.
    // Song seconds are divided by the playback speed (PlaybackSpeed) to get wall-clock seconds.
    private func refreshMixCountdown() {
        var at: Date?
        if isPlaying, let queued = queuedBlend, !queued.gapless, player.currentItem != nil {
            at = MixCountdown.mixAt(join: queued.outgoingEnd, position: elapsed(), speed: self.speed, now: Date())
        }
        WidgetSync.shared.mixCountdownChanged(at)
    }

    // MARK: gapless joins
    //
    // When AutoMix has no blend for a song change, the change is made gapless the same way: a short "join"
    // (the outgoing song's last second up to its last sound, then the incoming song from its first sound) is
    // played on the spare player with the AutoMix hand-over. Any failure leaves the plain change as it was.

    private var gaplessEnabled: Bool {
        return UserDefaults.standard.object(forKey: GaplessRules.gaplessKey) as? Bool ?? true
    }

    // One mark on the playing song (an observer on the player; the playing item itself is never changed).
    // `makeLeadSeconds` before the end the join is made; if the playhead is already past that, it is made now.
    private func scheduleGapless() {
        removeMark(&gaplessMark)
        guard exactJump == nil, gaplessEnabled, queuedBlend == nil, !waitingForRetry, let item = player.currentItem else { return }
        if blendTask != nil && blendIsGapless { return }
        guard queue.current != nil, upcomingForPlayer() != nil else { return }
        var duration = item.duration.seconds
        if !duration.isFinite || duration <= 0 { duration = Double(queue.current?.track.durationMs ?? 0) / 1000.0 }
        guard duration > 0 else { return }
        // A crossfade starts earlier, so the join is made that much earlier too.
        let at = duration - GaplessRules.makeLeadSeconds - CrossfadeRules.chosenSeconds()
        if item.currentTime().seconds >= at {
            gaplessMarkReached()
            return
        }
        let mark = CMTime(seconds: max(0.1, at), preferredTimescale: 600)
        gaplessMark = addMark(mark) { [weak self] in
            Task { @MainActor in self?.gaplessMarkReached() }
        }
    }

    private func gaplessMarkReached() {
        removeMark(&gaplessMark)
        // A blend (or join) is already lined up: nothing to do. A jump waits: planned after its swap, on the new player.
        guard queuedBlend == nil, exactJump == nil else { return }
        if blendTask != nil {
            if blendIsGapless { return }
            // A server blend is still being made: it cannot be ready in time, the join takes over.
            Log.shared.write("automix dropped reason=gapless takes over")
            cancelBlendWork()
        }
        beginGapless()
    }

    private func beginGapless() {
        guard gaplessEnabled else { return }
        guard blendTask == nil, queuedBlend == nil, !waitingForRetry,
              player.currentItem != nil, let current = queue.current,
              let upcoming = upcomingForPlayer() else { return }
        let pair = "\(current.id):\(upcoming.id)"
        guard !gaplessTried.contains(pair) else { return }
        let outFile = readyFile(for: current.track)
        let inFile = readyFile(for: upcoming.track)
        // How the playing song is played: a stream of an MP3 has another timeline than its file.
        var how = "file"
        if let item = player.currentItem, currentHow == "download" || loaders[ObjectIdentifier(item)] != nil {
            let text = (current.track.container + " " + current.track.codec).lowercased()
            how = text.contains("mp3") ? "streaming mp3" : "streaming"
        }
        let outSeconds = Double(current.track.durationMs ?? 0) / 1000.0
        let inSeconds = Double(upcoming.track.durationMs ?? 0) / 1000.0
        let neighbours = GaplessRules.albumNeighbours(
            outAlbum: current.track.albumKey, outDisc: current.track.disc, outTrack: current.track.number,
            inAlbum: upcoming.track.albumKey, inDisc: upcoming.track.disc, inTrack: upcoming.track.number)
        // Crossfade (0 = off): the join starts `fade` seconds earlier, so that much less time is left.
        let fade = CrossfadeRules.seconds(chosen: CrossfadeRules.chosenSeconds(), outSeconds: outSeconds,
                                          inSeconds: inSeconds, albumNeighbours: neighbours)
        let reason = GaplessRules.fallbackReason(
            currentHow: how, nextOnDisk: outFile != nil && inFile != nil,
            outSeconds: outSeconds, inSeconds: inSeconds,
            inRate: Double(upcoming.track.samplingRate ?? 48000), repeatOne: queue.repeatMode == .one,
            freeBytes: freeBytes(), secondsLeft: outSeconds - elapsed() - fade)
        if let reason = reason {
            let memo = "\(pair):\(reason)"
            if memo != gaplessLoggedSkip {
                gaplessLoggedSkip = memo
                Log.shared.write("gapless fallback reason=\(reason)")
            }
            if reason != "late" && reason != "file not on disk" { gaplessTried.insert(pair) }
            return
        }
        guard let outURL = outFile, let inURL = inFile else { return }
        let skipSilence = UserDefaults.standard.object(forKey: GaplessRules.skipSilenceKey) as? Bool ?? true
        let trim = GaplessRules.trims(skipSilence: skipSilence, albumNeighbours: neighbours)
        Log.shared.write("gapless start leftMs=\(Int((outSeconds - elapsed() - fade) * 1000))")
        blendRun += 1
        let run = blendRun
        blendIsGapless = true
        let outID = current.id
        let nextID = upcoming.id
        let queued = Date()
        blendTask = Task { [weak self] in
            do {
                // Making the join reads both songs: off the main thread, and at a higher priority
                // because the song is about to end.
                let (result, waitMs) = try await OffMain.run(priority: .userInitiated) {
                    let started = Date()
                    let made = try GaplessJoinMaker.make(out: outURL, incoming: inURL, trim: trim, fade: fade)
                    return (made, Int(started.timeIntervalSince(queued) * 1000))
                }
                Log.shared.write("gapless made waitMs=\(waitMs) totalMs=\(Int(Date().timeIntervalSince(queued) * 1000))")
                // Clean up old blend files afterwards, in the background (never delays the join).
                Task.detached(priority: .utility) { BlendFiles.removeOld(olderThan: 120) }
                guard let self = self, !Task.isCancelled, run == self.blendRun else { return }
                await self.applyBlend(result.blend, outgoingFile: outURL, incomingFile: inURL, outID: outID, nextID: nextID,
                                      run: run, gapless: true, cut: result.report)
            } catch {
                guard let self = self, !Task.isCancelled, run == self.blendRun else { return }
                self.gaplessTried.insert(pair)
                Log.shared.write("gapless fallback reason=maker failed")
            }
            if let self = self, run == self.blendRun { self.blendTask = nil }
        }
    }

    // Asks the maker for a blend (in the background) and splices it in when it arrives.
    private func beginBlend(out: QueueItem, incoming: QueueItem, pair: String) {
        guard let automix = automix,
              let outSong = blendSong(for: out.track), let inSong = blendSong(for: incoming.track) else {
            // A file is not on disk yet: this is tried again when the next download finishes.
            return
        }
        blendTried.insert(pair)
        blendRun += 1
        let run = blendRun
        blendIsGapless = false
        // Asking early must not move the blend earlier: the server sees the playhead no earlier than the window start.
        let total = Double(out.track.durationMs ?? 0) / 1000.0
        // "Mix into this now": the real playhead, and the blend may start 12 s from now (not the usual rule).
        let mixingNow = mixNow?.queueID == incoming.id
        let position = mixingNow ? elapsed()
            : AutoMixGap.serverPosition(position: elapsed(), duration: total, window: automix.window)
        let earliest: Double? = mixingNow ? MixNowRules.earliest(position: position) : nil
        // The one-off "Next mix style" (nil = the Settings style), remembered so a change of it asks again.
        let oneOff = automix.nextMixStyle
        blendAsked = true
        blendAskedStyle = oneOff
        Log.shared.write("automix ask leftMs=\(Int(max(0, total - elapsed()) * 1000))")
        blendTask = Task { [weak self] in
            do {
                let made = try await automix.make(out: outSong, in: inSong, position: position, earliest: earliest, oneOff: oneOff)
                guard let self = self, !Task.isCancelled, run == self.blendRun else { return }
                await self.applyBlend(made, outgoingFile: outSong.file, incomingFile: inSong.file, outID: out.id, nextID: incoming.id, run: run)
            } catch {
                guard let self = self, !Task.isCancelled, run == self.blendRun else { return }
                var why = "failed"
                if let known = error as? BlendError {
                    why = known.logName
                } else if case GufyError.notAllowed = error {
                    why = "not allowed"
                }
                Log.shared.write("automix skipped reason=\(why)")
                if self.mixNow != nil { self.mixNowFallback(reason: why) }
            }
            if let self = self, run == self.blendRun { self.blendTask = nil }
        }
    }

    // Puts a finished blend into the player: the current song ends early, the queued item becomes the blend.
    // The blend item is built completely (tracks loaded, playable, audio mix set) BEFORE it is queued,
    // and the playing item's audio mix is never touched. Timing lines go to the log (no names).
    private func applyBlend(_ made: MadeBlend, outgoingFile: URL, incomingFile: URL, outID: Int, nextID: Int, run: Int,
                            gapless: Bool = false, cut: GaplessJoinMaker.Report? = nil) async {
        let began = Date()
        let pairKey = "\(outID):\(nextID)"
        let tag = gapless ? "gapless" : "automix"      // log word: joins are told apart from AutoMix
        // A gapless join that cannot be played is not retried for this pair: the plain change stays.
        func giveUpGapless(_ why: String) {
            blendInFlight = []
            refreshBlendGuard()
            gaplessTried.insert(pairKey)
            Log.shared.write("gapless fallback reason=\(why)")
        }
        func ms() -> Int { Int(Date().timeIntervalSince(began) * 1000) }
        let planned = made.splice
        func stale(_ item: AVPlayerItem?) -> String? {
            return BlendApplyCheck.staleReason(
                runMatches: run == blendRun, cancelled: Task.isCancelled,
                currentIsOutgoing: item != nil && player.currentItem === item,
                outgoingIdMatches: queue.current?.id == outID, nextIdMatches: queue.itemAfterEnd()?.id == nextID,
                alreadyQueued: queuedBlend != nil,
                secondsLeft: planned.outgoingEnd - elapsed())
        }
        guard let outItem = player.currentItem, stale(outItem) == nil else {
            let why = stale(player.currentItem) ?? "changed"
            Log.shared.write("\(tag) dropped reason=\(why) (stale)")
            if why == "late", !gapless, mixNow != nil { mixNowFallback(reason: "late") }
            return
        }
        Log.shared.write("\(tag) arrival start")
        guard FileManager.default.fileExists(atPath: made.file.path) else {
            Log.shared.write("\(tag) skipped reason=file missing")
            return
        }
        // Line both joins up with the way this phone decodes the two songs (off the main thread, tens of ms).
        var alignedSplice = planned
        if let edges = made.edges {
            let measured = Date()
            let outcome = try? await OffMain.run(priority: .userInitiated) {
                JoinMeasure.align(splice: made.splice, edges: edges, outgoing: outgoingFile, incoming: incomingFile)
            }
            if let outcome = outcome {
                alignedSplice = outcome.splice
                func text(_ frames: Int?) -> String {
                    guard let frames = frames else { return "unclear" }
                    return String(format: "%.2f", Double(frames) * 1000 / Double(edges.rate))
                }
                Log.shared.write("\(tag) aligned outMs=\(text(outcome.outFrames)) inMs=\(text(outcome.inFrames)) took=\(Int(Date().timeIntervalSince(measured) * 1000))")
            }
        }
        let splice = alignedSplice
        blendInFlight = [made.file]
        refreshBlendGuard()
        // Preferred: one flat file (blend, then the rest of the song) written off the main thread, played as a
        // plain item. If that fails (disk full, unreadable file) the two-part composition is used instead.
        var flatURL: URL?
        // Song time minus item time. The flat file knows it to the frame.
        var songOffset = splice.incomingOffset
        let asset: AVAsset
        let wrote = Date()
        do {
            let folder = BlendFiles.folder
            let blendFile = made.file
            let oldAge: TimeInterval = gapless ? 120 : 30 * 60
            let result = try await OffMain.run(priority: .userInitiated) {
                BlendFiles.removeOld(olderThan: oldAge)
                return try FlatBlendFile.make(blend: blendFile, incoming: incomingFile, splice: splice, folder: folder)
            }
            flatURL = result.url
            songOffset = result.songOffset
            blendInFlight = [made.file, result.url]
            refreshBlendGuard()
            let flatMs = Int(Date().timeIntervalSince(wrote) * 1000)
            Log.shared.write("\(tag) flat file ms=\(flatMs) frames=\(result.frames)")
            if gapless, let cut = cut {
                let bytes = ((try? FileManager.default.attributesOfItem(atPath: result.url.path))?[.size] as? NSNumber)?.int64Value ?? 0
                Log.shared.write("gapless join cutOutMs=\(cut.cutOutMs) cutInMs=\(cut.cutInMs) fadeMs=\(cut.fadeMs) makeMs=\(cut.makeMs) flatMs=\(flatMs) mb=\(bytes / 1_000_000)")
            }
            let flat = AVURLAsset(url: result.url)
            guard try await flat.load(.isPlayable) else { throw BlendComposition.Failure() }
            asset = flat
        } catch {
            if gapless {
                // No composition fallback for a gapless join.
                if let url = flatURL { try? FileManager.default.removeItem(at: url) }
                giveUpGapless("flat failed")
                return
            }
            Log.shared.write("\(tag) flat file failed (\(type(of: error))), using composition")
            if let url = flatURL { try? FileManager.default.removeItem(at: url) }
            flatURL = nil
            songOffset = splice.incomingOffset
            blendInFlight = [made.file]
            refreshBlendGuard()
            do {
                let composition = try await BlendComposition.make(blend: made.file, incoming: incomingFile, splice: splice)
                // Make sure the player will not have to load or reject anything when it gets the item.
                let playable = try await composition.load(.isPlayable)
                guard playable else { throw BlendComposition.Failure() }
                asset = composition
            } catch {
                blendInFlight = []
                refreshBlendGuard()
                Log.shared.write("\(tag) skipped reason=unplayable")
                return
            }
        }
        let blendFiles = [made.file] + (flatURL.map { [$0] } ?? [])
        let blendItem = AVPlayerItem(asset: asset)
        // Give it its number and audio mix now, while it is not in the queue.
        tokenCounter += 1
        let token = tokenCounter
        if let equalizer = AppServices.equalizer { await equalizer.attachAndWait(to: blendItem, token: token, continuesPrevious: true,
                                                                  song: queue.itemAfterEnd()?.track, previous: queue.current?.track) }
        // Things may have changed while the item was built.
        if let reason = stale(outItem) {
            blendInFlight = []
            refreshBlendGuard()
            Log.shared.write("\(tag) dropped reason=\(reason) (stale)")
            return
        }
        // The outgoing song hands over at the blend's start (in its own item time).
        let stopAt = splice.outgoingEnd - offset(of: outItem)
        guard BlendHandover.isStopSafe(stopAt: stopAt, itemDuration: outItem.duration.seconds) else {
            blendInFlight = []
            refreshBlendGuard()
            if gapless { gaplessTried.insert(pairKey) }
            Log.shared.write("\(tag) dropped reason=near end")
            return
        }
        // The blend waits on a spare player. The playing song, its audio mix and its player are not touched.
        let spare = AVQueuePlayer()
        spare.automaticallyWaitsToMinimizeStalling = false     // needed to start at an exact time
        spare.defaultRate = Float(self.speed)
        preparingSpare = spare
        defer { preparingSpare = nil }
        let registered = register(blendItem, presetToken: token)
        spare.insert(blendItem, after: nil)
        let ready = await prepareSpare(spare, item: blendItem)
        let late = ready ? stale(outItem) : "not ready"
        if let reason = late {
            discardSpare(spare)
            blendInFlight = []
            refreshBlendGuard()
            Log.shared.write("\(tag) dropped reason=\(reason) (stale)")
            if reason == "late", !gapless, mixNow != nil { mixNowFallback(reason: "late") }
            return
        }
        queuedBlend = AppliedBlend(token: registered.token, outgoing: outItem, offset: songOffset,
                                   incomingFrom: splice.incomingFrom, outgoingEnd: splice.outgoingEnd, flat: flatURL, files: blendFiles,
                                   nextID: nextID, stopAt: stopAt, blendSeconds: splice.blendSeconds,
                                   gapless: gapless, cutOutMs: cut?.cutOutMs ?? 0, cutInMs: cut?.cutInMs ?? 0)
        armed = Armed(spare: spare, item: blendItem, plannedHost: nil, task: nil)
        blendInFlight = []
        refreshBlendGuard()
        Log.shared.write("\(tag) spliced ms=\(ms()) source=\(flatURL != nil ? "flat" : "composition")")
        scheduleHandover()
    }

    // MARK: hand-over to a second player
    //
    // The blend never goes into the playing player: changing the playing item froze the sound for half a
    // second, every time. Instead it waits ready on a spare player. About 3 s before the splice the spare is
    // told to start at an exact host time (taken from the playing item's own clock). At that moment the old song
    // crossfades into the spare over ~30 ms with the players' volumes (it acts when the sound is made, needs no undoing if the
    // blend is dropped, and does not depend on how far ahead the audio tap runs), the old player pauses, and the
    // spare becomes `player`. Anything that disturbs this (pause, seek, skip, a new queue) cancels it first.

    private struct Armed {
        let spare: AVQueuePlayer
        let item: AVPlayerItem
        var plannedHost: Double?          // set once the spare has been told when to start
        var plan: Plan?                   // what that start was worked out from
        var needsPreroll = false          // its start was called off: get its first audio ready again
        var task: Task<Void, Never>?      // the wait for the splice

        struct Plan {
            let spliceHost: Double        // when the old player passes the splice
            let target: Double            // the splice in the old song's time
            let join: Double              // and in the blend's
            let outLate: Double           // how late the mixer makes each of them there (StemShared.delay)
            let inLate: Double
        }
    }
    private var armed: Armed?
    private var preparingSpare: AVQueuePlayer?   // a spare that is still being got ready

    // What one hand-over measured (the simulator test reads these).
    struct HandoverReport {
        let startErrorMs: Double      // how late the new player started (negative = early)
        let plannedInMs: Double       // how long before the splice the start was planned
        let fadeMs: Double            // old song's fade, from its first step to the pause
        var joinedAt: Double = 0      // seconds into the blend where a late hand-over joined it
        var gapless = false           // a gapless join, not an AutoMix blend
        var cutOutMs = 0              // silence cut from the outgoing song's end (gapless only)
        var cutInMs = 0               // silence cut from the incoming song's start (gapless only)
        var outLate = 0.0             // how late the mixer made the old song and the new one (seconds of song)
        var inLate = 0.0
        var outLateHeard = 0.0        // and how late they really were, once both had played there (for tests)
        var inLateHeard = 0.0
        let at = ProcessInfo.processInfo.systemUptime   // when the swap happened (for tests)
    }
    private(set) var handoverReports: [HandoverReport] = []
    // For tests: makes the hand-over wake up late, this many seconds before the splice.
    var testWakeLeft: Double?
    // For tests: a blend is ready and waiting for its hand-over.
    var blendIsLinedUp: Bool { queuedBlend != nil }

    private func hostNow() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    // Waits until the blend item can play and the spare has its first audio ready. False when it cannot.
    private func prepareSpare(_ spare: AVQueuePlayer, item: AVPlayerItem) async -> Bool {
        let deadline = Date().addingTimeInterval(4)
        while item.status != .readyToPlay {
            if item.status == .failed || Date() > deadline || Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        let once = OnceFlag()
        let finished = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            spare.preroll(atRate: 1.0) { ok in if once.take() { cont.resume(returning: ok) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if once.take() { cont.resume(returning: false) } }
        }
        if !finished { Log.shared.write("automix spare preroll did not finish") }
        return item.status == .readyToPlay
    }

    // After a start was called off: back to the blend's first sample, with its audio ready.
    // `at` is where in the blend it should start (0 = the first sample; later for a late join).
    // `force`: go away and back even when it is there already, so its sound is made again.
    private func prerollAgain(_ spare: AVQueuePlayer, token: Int, at: Double = 0, force: Bool = false) async {
        if force { _ = await spare.seek(to: WholeFrameTime.time(at + 0.5), toleranceBefore: .zero, toleranceAfter: .zero) }
        if force || abs(spare.currentTime().seconds - at) > 0.001 {
            // The jump throws the sound made so far away. The tap may make the new one only when the spare starts,
            // so what it wrote about the old one must not count any more.
            StemShared.shared.forgetSound(ofItem: token)
            _ = await spare.seek(to: WholeFrameTime.time(at), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if Task.isCancelled || spare.currentItem == nil { return }     // given up meanwhile
        _ = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let once = OnceFlag()
            spare.preroll(atRate: 1.0) { ok in if once.take() { cont.resume(returning: ok) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if once.take() { cont.resume(returning: false) } }
        }
    }

    // Gets the spare's first audio ready at `at`, as late as the mixer makes everything now. Sound that was made before
    // the mixer was switched on is made again. False when it still would fall back (then it is played as it is).
    // (Not private: MixerDelayTests checks it with a real player.)
    func primeSpare(_ spare: AVQueuePlayer, token: Int, at: Double) async -> Bool {
        for _ in 0..<2 {          // twice: the mixer can be switched on during the first
            await prerollAgain(spare, token: token, at: at, force: StemShared.shared.wouldFallBack(item: token, at: at))
            if Task.isCancelled || !StemShared.shared.wouldFallBack(item: token, at: at) { return true }
        }
        Log.shared.write("handover spare not made again for the mixer")
        return false
    }

    // The stem mixer or Stage was changed (StemMixerModel, right after the taps were told). A start that is already
    // planned was worked out from how late the two songs were: when that is no longer right, plan again if there is time.
    func mixerSwitched() {
        guard let queued = queuedBlend, let state = armed, state.plannedHost != nil, let plan = state.plan,
              let out = tokens[ObjectIdentifier(queued.outgoing)],
              plan.spliceHost - hostNow() > BlendHandover.replanRoom else { return }
        let stems = StemShared.shared
        if stems.delay(ofItem: out, at: plan.target) == plan.outLate, !stems.wouldFallBack(item: queued.token, at: plan.join) { return }
        Log.shared.write("handover planned again: mixer switched")
        disarm()
        scheduleHandover()
    }

    private func discardSpare(_ spare: AVQueuePlayer) {
        spare.pause()
        spare.removeAllItems()
        tidyTokens()
    }

    // Plans the wait for the splice from where the playing song is now. Called when the blend arrives and
    // again after play and after a seek.
    private func scheduleHandover() {
        guard let queued = queuedBlend, var state = armed, isPlaying,
              let item = player.currentItem, item === queued.outgoing else { return }
        state.task?.cancel()
        let position = item.currentTime().seconds
        if BlendHandover.plan(stopAt: queued.stopAt, position: position) == .tooLate,
           BlendHandover.lateJoin(stopAt: queued.stopAt, position: position, itemDuration: item.duration.seconds,
                                  blendSeconds: queued.blendSeconds) == nil {
            armed = state
            dropQueuedBlend(reason: "late")
            return
        }
        let token = queued.token
        state.task = Task { [weak self] in await self?.runHandover(token: token) }
        armed = state
    }

    // Stops a pending hand-over but keeps the blend ready: the spare is told not to start, the volume comes back.
    private func disarm() {
        guard var state = armed else { return }
        state.task?.cancel()
        state.task = nil
        if state.plannedHost != nil {
            state.spare.pause()
            state.plannedHost = nil
            state.plan = nil
            state.needsPreroll = true
        }
        player.volume = 1
        armed = state
    }

    // The whole wait, start, fade and swap. Every step checks that nothing cancelled it meanwhile.
    // If the old song is not where the plan expects it (it stalled, or has only just resumed), the spare is told
    // not to start and the plan is made again from where the song really is (a few tries, while there is time).
    private func runHandover(token: Int) async {
        func alive() -> Bool { !Task.isCancelled && queuedBlend?.token == token && armed != nil }
        // Waits for the arming moment in naps, looking at the song's real position after each one (a single long
        // sleep can wake up late on a real phone). `overslept` is the worst wake-up delay seen, for the log.
        var overslept = 0.0
        while true {
            guard alive(), let queued = queuedBlend, let out = player.currentItem,
                  out === queued.outgoing, isPlaying else { return }
            let position = out.currentTime().seconds
            if !position.isFinite { try? await Task.sleep(for: .milliseconds(50), tolerance: .zero); continue }
            let nap = BlendHandover.nap(stopAt: queued.stopAt, position: position)
            if nap <= 0 { break }
            let began = hostNow()
            // The nap is song time: on the wall clock it is longer when slowed, shorter when sped up.
            let wallNap = PlaybackSpeed.wallSeconds(nap, speed: self.speed)
            try? await Task.sleep(for: .seconds(wallNap), tolerance: .zero)
            overslept = max(overslept, (hostNow() - began) - wallNap)
        }
        // For tests: wake up late, only this many seconds before the splice.
        if let left = testWakeLeft {
            while alive(), let o = player.currentItem, let stop = queuedBlend?.stopAt, o.currentTime().seconds < stop - left {
                try? await Task.sleep(for: .milliseconds(20), tolerance: .zero)
            }
        }
        var primed = true         // false: the spare could not be made ready for the mixer; do not keep trying
        for attempt in 1...3 {
            if let state = armed, state.needsPreroll || (primed && StemShared.shared.wouldFallBack(item: token, at: 0)) {
                armed?.needsPreroll = true       // stays set when this is cancelled half way
                primed = await primeSpare(state.spare, token: token, at: 0)
                guard alive() else { return }
                armed?.needsPreroll = false
            }
            guard let queued = queuedBlend, let state = armed, let out = player.currentItem,
                  out === queued.outgoing, isPlaying else { return }
            // 0. The old song must really be moving at normal speed (right after a resume or a seek the audio
            // takes a moment to start and its position can jump): watch it for 100 ms and see it keep time.
            var settled = false
            var tries = 0
            while !settled {
                tries += 1
                guard alive(), tries < 40 else {
                    if alive() { Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover cancelled reason=not moving"); dropQueuedBlend(reason: "not moving") }
                    return
                }
                if player.rate == 0 || player.timeControlStatus != .playing {
                    try? await Task.sleep(for: .milliseconds(50), tolerance: .zero)
                    continue
                }
                let pos0 = out.currentTime().seconds
                let host0 = hostNow()
                try? await Task.sleep(for: .milliseconds(100), tolerance: .zero)
                guard alive() else { return }
                let moved = out.currentTime().seconds - pos0
                let passed = hostNow() - host0
                // The song moves `speed` song seconds per wall second.
                settled = BlendHandover.keepsTime(moved: moved, passed: passed * self.speed)
            }
            // 1. Where does the splice fall on the host clock?
            var position = out.currentTime().seconds
            var now = hostNow()
            // Too late to arm for the planned splice: join the blend a little way in, if that can be done cleanly.
            var join = 0.0
            if BlendHandover.plan(stopAt: queued.stopAt, position: position) == .tooLate {
                guard let x = BlendHandover.lateJoin(stopAt: queued.stopAt, position: position, itemDuration: out.duration.seconds,
                                                     blendSeconds: queued.blendSeconds) else {
                    Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover late leftMs=\(Int((queued.stopAt - position) * 1000)) oversleptMs=\(Int(overslept * 1000)) background=\(appInBackground)")
                    dropQueuedBlend(reason: "late")
                    return
                }
                join = WholeFrameTime.seconds(x)     // between two frames karaoke would be one off
                // The spare goes to that spot in the blend and gets its first audio ready (it is back at 0 if called off).
                armed?.needsPreroll = true
                primed = await primeSpare(state.spare, token: token, at: join)
                guard alive() else { return }
                position = out.currentTime().seconds
                now = hostNow()
                if !BlendHandover.hasRoom(joinAt: queued.stopAt + join, position: position) {
                    Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover replanned attempt=\(attempt) (late join came too close)")
                    if attempt == 3 { dropQueuedBlend(reason: "late"); return }
                    continue
                }
            }
            // The mixer was switched on since the spare got ready: make its first sound again.
            if primed, attempt < 3, StemShared.shared.wouldFallBack(item: token, at: join) {
                armed?.needsPreroll = true
                continue
            }
            let target = queued.stopAt + join      // the old song's own time at the join
            var converted: Double?
            if let timebase = out.timebase {
                let t = CMSyncConvertTime(CMTime(seconds: target, preferredTimescale: 48000),
                                          from: timebase, to: CMClockGetHostTimeClock())
                if t.isValid, !t.isIndefinite { converted = t.seconds }
            }
            let splice = BlendHandover.plannedHost(converted: converted, now: now, stopAt: target, position: position,
                                                   speed: self.speed)
            // The stem mixer can make either song's sound come out late, and not always both.
            let outLate = tokens[ObjectIdentifier(out)].map { StemShared.shared.delay(ofItem: $0, at: target) } ?? 0
            let inLate = StemShared.shared.delay(ofItem: token, at: join)
            let times = BlendHandover.times(spliceHost: splice, outLate: outLate, inLate: inLate, speed: self.speed)
            // 2. Tell the spare when to start.
            // It starts silent: the crossfade below brings it up as the old song goes down.
            state.spare.volume = 0
            state.spare.setRate(Float(self.speed), time: WholeFrameTime.time(join),
                                atHostTime: CMTime(seconds: times.start, preferredTimescale: 1_000_000_000))
            armed?.plannedHost = times.start
            armed?.plan = Armed.Plan(spliceHost: splice, target: target, join: join, outLate: outLate, inLate: inLate)
            let plannedInMs = (splice - now) * 1000
            Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover planned inMs=\(Int(plannedInMs)) oversleptMs=\(Int(overslept * 1000)) mixerLateMs=\(Int(outLate * 1000))/\(Int(inLate * 1000))")
            if join > 0 { Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover joined late byMs=\(Int(join * 1000))") }
            // 3. Wait until just before the splice.
            try? await Task.sleep(for: .seconds(BlendHandover.fadeWait(plannedHost: splice, now: hostNow())), tolerance: .zero)
            guard alive() else { return }
            // 4. Still where the plan expects it, and the blend still fine?
            let still = player.currentItem === out && isPlaying && state.item.status == .readyToPlay
            let woke = out.currentTime().seconds
            var onPlan = still && BlendHandover.onPlan(stopAt: target, position: woke)
            if still, !onPlan, BlendHandover.lateFadeOK(stopAt: target, position: woke,
                                                         spareSeconds: state.spare.currentTime().seconds - join + outLate - inLate,
                                                         sparePlaying: state.spare.rate != 0) {
                // Woke late, but the spare started on time and is in step: fade now (same music on both).
                Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover woke late byMs=\(Int((woke - target) * 1000))")
                onPlan = true
            }
            if !onPlan {
                // Call the start off and plan again from where the old song really is.
                state.spare.pause()
                armed?.plannedHost = nil
                armed?.plan = nil
                Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover replanned attempt=\(attempt)")
                if attempt == 3 || state.item.status != .readyToPlay {
                    dropQueuedBlend(reason: "off plan")
                    return
                }
                armed?.needsPreroll = true
                continue
            }
            // An old song that comes out late still has the last of its part to play.
            if outLate > 0 {
                try? await Task.sleep(for: .seconds(max(0, times.fade - hostNow())), tolerance: .zero)
                guard alive() else { return }
            }
            // 5. Crossfade from the old song to the spare. The volumes follow the clock, so a late step
            // just jumps further and the fade still ends about 30 ms after it began.
            Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover started")
            let fadeBegan = hostNow()
            // Both have played the join by now, so this is what the mixer really did to them. Read before the fade: on a
            // busy phone the system can build the old song's tap anew during it, and its note then starts from nothing.
            let outHeard = tokens[ObjectIdentifier(out)].map { StemShared.shared.delay(ofItem: $0, at: target) } ?? 0
            let inHeard = StemShared.shared.delay(ofItem: token, at: join)
            let fadeLength = BlendHandover.fadeStepSeconds * Double(BlendHandover.fadeSteps)
            while true {
                let fraction = (hostNow() - fadeBegan) / fadeLength
                if fraction >= 1 { break }
                let volumes = BlendHandover.crossfade(fraction)
                player.volume = volumes.old
                state.spare.volume = volumes.new
                try? await Task.sleep(for: .seconds(BlendHandover.fadeStepSeconds), tolerance: .zero)
                guard alive() else { return }
            }
            state.spare.volume = 1
            player.volume = 0
            guard let current = armed else { return }
            completeHandover(queued, current, plannedInMs: plannedInMs, fadeMs: (hostNow() - fadeBegan) * 1000, joinedAt: join,
                             outHeard: outHeard, inHeard: inHeard)
            return
        }
    }

    // True when the app is not on screen (for the log only).
    private var appInBackground: Bool { !app.isFake && UIApplication.shared.applicationState != .active }

    // The swap. One synchronous step on the main thread, so nothing else can run in the middle.
    private func completeHandover(_ queued: AppliedBlend, _ state: Armed, plannedInMs: Double, fadeMs: Double, joinedAt: Double,
                                  outHeard: Double, inHeard: Double) {
        let old = player
        let spare = state.spare
        spare.volume = 1
        old.pause()
        let planned = state.plannedHost ?? hostNow()
        let startError = BlendHandover.startErrorMs(hostNow: hostNow(), plannedHost: planned,
                                                    spareSeconds: PlaybackSpeed.wallSeconds(spare.currentTime().seconds - joinedAt, speed: self.speed))
        // Let go of the old player first: its marks and subscriptions, so it going quiet is not read as a song change.
        removeMark(&streamBoundary)
        removeMark(&stemMark)
        removeMark(&blendBoundary)
        playerBag.removeAll()
        // A next song still being got ready for the old player must not land in the new one.
        preloadTask?.cancel()
        preloadTask = nil
        pendingPreload = nil
        player = spare
        armed = nil
        watchPlayer(skipFirst: true)
        // The usual "the next song started" bookkeeping, once.
        queuedBlend?.joinedAt = joinedAt         // the edge visualizer sweeps over what is left of the blend
        tokens[ObjectIdentifier(state.item)] = queued.token
        nextToken = queued.token
        nextQueueID = queued.nextID
        currentItemChanged()
        old.removeAllItems()
        old.volume = 1
        tidyTokens()
        handoverReports.append(HandoverReport(startErrorMs: startError, plannedInMs: plannedInMs, fadeMs: fadeMs, joinedAt: joinedAt,
                                               gapless: queued.gapless, cutOutMs: queued.cutOutMs, cutInMs: queued.cutInMs,
                                               outLate: state.plan?.outLate ?? 0, inLate: state.plan?.inLate ?? 0,
                                               outLateHeard: outHeard, inLateHeard: inHeard))
        Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover done startErrMs=\(Int(startError)) fadeMs=\(Int(fadeMs))")
        // Safety net: the new player must really be playing a moment from now.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self = self, self.player === spare, self.isPlaying else { return }
            if spare.rate == 0 || spare.currentTime().seconds < joinedAt + 0.1 {
                Log.shared.write("\(queued.gapless ? "gapless" : "automix") handover recover rate=\(spare.rate)")
                self.startPlaying(spare)
            }
        }
    }

    // MARK: exact jump (a jump in a song that began while it was downloading)
    //
    // Such a song has no exact timing, so a jump carries on from its finished file. Loading that file takes most of a
    // second. It loads on a spare player while the old one plays on, and then the two swap with the crossfade of the
    // hand-over, so the old spot is heard a little longer instead of silence. Until the swap `elapsed()` already
    // answers the new spot. One task per jump does the work; anything that changes its plan (another jump, pause,
    // play, a new speed) bumps `version` and the task goes round again. Everything that empties the player goes
    // through resetBlend(), which cancels it. When it cannot work the file is loaded the old way.

    private final class ExactJump {
        let spare: AVQueuePlayer
        let old: AVPlayerItem
        let track: Track
        var item: AVPlayerItem?
        var token = 0
        var target: Double
        var version = 0
        var remake = false              // the sound got ready so far must not be used (made during a soft pause)
        var undisturbed = true          // no pause, play or speed change: the silence can be worked out
        var task: Task<Void, Never>?
        let firstTap: Double            // host time of the first jump, and where the old song was then
        let oldFrom: Double
        var lastTap: Double
        var loadMs = 0.0                // for the log: until the file could play, and getting its first sound ready
        var primeMs = 0.0

        init(spare: AVQueuePlayer, old: AVPlayerItem, track: Track, target: Double, now: Double, oldFrom: Double) {
            self.spare = spare
            self.old = old
            self.track = track
            self.target = target
            firstTap = now
            lastTap = now
            self.oldFrom = oldFrom
        }
    }
    private var exactJump: ExactJump?

    // What one exact jump measured (the simulator tests read these).
    struct JumpReport {
        let heard: Bool               // false: swapped while paused
        let waitMs: Double            // from the (last) tap until the new spot is heard
        let silenceMs: Double?        // of that, how long the old song was not moving (nil: paused in between)
        let startErrorMs: Double      // how late the new player started (negative = early)
    }
    private(set) var jumpReports: [JumpReport] = []
    // For tests: an exact jump is waiting for its swap; and a wait of this many seconds before its file is loaded.
    var jumpIsWaiting: Bool { exactJump != nil }
    var testJumpHold: Double?
    // For tests: the item in the player that is heard, and that item's own time.
    var testSound: (item: ObjectIdentifier, seconds: Double)? {
        player.currentItem.map { (ObjectIdentifier($0), $0.currentTime().seconds) }
    }

    // This close to the end the spare could run out before the swap: load the file the old way.
    private func isNearEnd(_ seconds: Double) -> Bool { duration > 0 && seconds > duration - 1 }

    private func startExactJump(track: Track, file: URL, old: AVPlayerItem, to target: Double) {
        let tapped = hostNow()
        let oldFrom = old.currentTime().seconds
        resetBlend()
        let spare = AVQueuePlayer()
        spare.automaticallyWaitsToMinimizeStalling = false    // needed for a start at an exact host time
        spare.defaultRate = Float(self.speed)
        spare.volume = 0
        let jump = ExactJump(spare: spare, old: old, track: track, target: target, now: tapped, oldFrom: oldFrom)
        exactJump = jump
        player.actionAtItemEnd = .pause      // the old song's end must not move the queue on
        Log.shared.write("jump waits for the finished file")
        jump.task = Task { [weak self] in await self?.runExactJump(jump, file: file) }
        // Never wait for ever. (While paused there is no hurry, and a slow soft pause must not be cut short.)
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(8))
                guard let self = self, self.exactJump === jump else { return }
                if self.isPlaying { self.giveUpExactJump(reason: "slow"); return }
            }
        }
    }

    // Another jump while the first one waits: the same spare goes to the new spot.
    private func retargetExactJump(_ jump: ExactJump, to target: Double) {
        if isNearEnd(target) {
            jump.target = target
            giveUpExactJump(reason: "near the end")
            return
        }
        if target == jump.target { jump.remake = true }
        jump.target = target
        jump.lastTap = hostNow()
        jump.version += 1
        jump.spare.pause()
        jump.spare.volume = 0
        jump.spare.cancelPendingPrerolls()
        jump.item?.cancelPendingSeeks()
        player.volume = 1
    }

    // Pause, play or a new speed while a jump waits: the spare must not start as planned, and its sound is made again.
    private func holdExactJump() {
        guard let jump = exactJump else { return }
        jump.version += 1
        jump.remake = true
        jump.undisturbed = false
        jump.spare.pause()
        jump.spare.volume = 0
        jump.spare.cancelPendingPrerolls()
        player.volume = 1
    }

    private func cancelExactJump() {
        guard let jump = exactJump else { return }
        exactJump = nil
        jump.task?.cancel()
        VoiceShared.shared.setNextItem(token: 0)
        player.actionAtItemEnd = .advance
        player.volume = 1
        discardSpare(jump.spare)
    }

    // The old way: empty the player and load the finished file at the new spot.
    private func giveUpExactJump(reason: String) {
        guard let jump = exactJump else { return }
        let target = jump.target
        Log.shared.write("jump loads the file directly reason=\(reason)")
        cancelExactJump()
        loadCurrent(play: isPlaying, reason: "exact", startAt: target)
    }

    private func runExactJump(_ jump: ExactJump, file: URL) async {
        func alive() -> Bool { !Task.isCancelled && exactJump === jump }
        // Loading the old way ends a soft pause at once: let it finish first.
        func giveUp(_ reason: String) async {
            while alive(), fadeOutTask != nil { try? await Task.sleep(for: .milliseconds(10)) }
            if alive() { giveUpExactJump(reason: reason) }
        }
        if let hold = testJumpHold { try? await Task.sleep(for: .seconds(hold)) }
        guard alive() else { return }
        let began = hostNow()

        // 1. The finished file on the spare, with its audio mix and its number.
        let item = localItem(file)
        let token: Int
        if let equalizer = AppServices.equalizer, equalizer.wantsTap {
            tokenCounter += 1
            token = tokenCounter
            await equalizer.attachAndWait(to: item, token: token, continuesPrevious: true, song: jump.track, previous: jump.track)
            guard alive() else { return }
            _ = register(item, presetToken: token)
            tokens[ObjectIdentifier(item)] = token      // other items may have got a number meanwhile
        } else {
            token = register(item, song: jump.track).token
        }
        jump.item = item
        jump.token = token
        // Karaoke takes the voice out of this item too, from its first sound.
        VoiceShared.shared.setNextItem(token: token)
        let spare = jump.spare
        spare.insert(item, after: nil)
        let deadline = hostNow() + 4
        while item.status != .readyToPlay {
            if item.status == .failed || hostNow() > deadline { await giveUp("not ready"); return }
            try? await Task.sleep(for: .milliseconds(10), tolerance: .zero)
            guard alive() else { return }
        }

        jump.loadMs = (hostNow() - began) * 1000

        // 2. Go to the spot, start, swap. Round again whenever the plan was changed meanwhile.
        plan: while true {
            // A soft pause: the sound for afterwards is made once the old song has gone quiet.
            while alive(), !isPlaying, fadeOutTask != nil { try? await Task.sleep(for: .milliseconds(10)) }
            guard alive() else { return }
            let version = jump.version
            let target = jump.target
            let remake = jump.remake
            let primeBegan = hostNow()
            jump.remake = false
            if remake { await prerollAgain(spare, token: token, at: target, force: true) }
            guard alive() else { return }
            if version != jump.version { continue }
            _ = await primeSpare(spare, token: token, at: target)
            guard alive() else { return }
            if version != jump.version { continue }
            jump.primeMs = (hostNow() - primeBegan) * 1000
            guard item.status == .readyToPlay, spare.currentItem === item else { await giveUp("failed"); return }
            if !isPlaying {
                // Paused: nothing is heard, so just swap.
                completeExactJump(jump, item: item, start: nil, fadeBegan: hostNow(), oldAt: 0)
                return
            }
            let speed = self.speed
            let inLate = StemShared.shared.delay(ofItem: token, at: target)
            let start = hostNow() + 0.1
            spare.volume = 0
            spare.setRate(Float(speed), time: WholeFrameTime.time(target),
                          atHostTime: CMTime(seconds: start, preferredTimescale: 1_000_000_000))
            // The mixer can make its first sound come out late: fade when it is there.
            let heardAt = start + PlaybackSpeed.wallSeconds(inLate, speed: speed)
            try? await Task.sleep(for: .seconds(max(0, heardAt - hostNow())), tolerance: .zero)
            guard alive() else { return }
            if version != jump.version { continue }
            let fadeBegan = hostNow()
            let oldAt = jump.old.currentTime().seconds
            let fadeLength = BlendHandover.fadeStepSeconds * Double(BlendHandover.fadeSteps)
            while true {
                let fraction = (hostNow() - fadeBegan) / fadeLength
                if fraction >= 1 { break }
                let volumes = BlendHandover.crossfade(fraction)
                player.volume = volumes.old
                spare.volume = volumes.new
                try? await Task.sleep(for: .seconds(BlendHandover.fadeStepSeconds), tolerance: .zero)
                guard alive() else { return }
                if version != jump.version { continue plan }
            }
            guard item.status == .readyToPlay, spare.currentItem === item else { await giveUp("failed"); return }
            completeExactJump(jump, item: item, start: start, fadeBegan: fadeBegan, oldAt: oldAt)
            return
        }
    }

    // The swap. One synchronous step on the main thread, so nothing else can run in the middle. It is still the same song:
    // the queue does not move, and the bookkeeping is that of loadCurrent(reason: "exact").
    // `start`: when the spare was told to start (nil: paused). `oldAt`: where the old song was when the fade began.
    private func completeExactJump(_ jump: ExactJump, item: AVPlayerItem, start: Double?, fadeBegan: Double, oldAt: Double) {
        let old = player
        let spare = jump.spare
        spare.volume = 1
        old.pause()
        let speed = self.speed
        var startError = 0.0
        var silence: Double?
        if let start = start {
            startError = BlendHandover.startErrorMs(hostNow: hostNow(), plannedHost: start,
                                                    spareSeconds: PlaybackSpeed.wallSeconds(spare.currentTime().seconds - jump.target, speed: speed))
            if jump.undisturbed {
                let moved = PlaybackSpeed.wallSeconds(oldAt - jump.oldFrom, speed: speed)
                silence = max(0, (fadeBegan - jump.firstTap) - moved) * 1000
            }
        }
        // Let go of the old player first: its marks and subscriptions, so it going quiet is not read as a song change.
        removeMark(&streamBoundary)
        removeMark(&stemMark)
        removeMark(&blendBoundary)
        removeMark(&gaplessMark)
        playerBag.removeAll()
        exactJump = nil
        player = spare
        trackedItem = item
        watchPlayer(skipFirst: true)
        forgetQueued()
        lastLoad = Date()
        itemStartedAt = Date()
        waitingSince = nil
        extrasFreed = false
        loadGeneration += 1
        errorMessage = nil
        savedPosition = jump.target
        currentHow = "file"
        old.removeAllItems()
        old.volume = 1
        tidyTokens()
        tellKaraoke()
        VoiceShared.shared.setNextItem(token: 0)
        listening?.trackStarted(jump.track, playing: isPlaying, retry: true, repeatOne: queue.repeatMode == .one)
        jumpReports.append(JumpReport(heard: start != nil, waitMs: (fadeBegan - jump.lastTap) * 1000,
                                      silenceMs: silence, startErrorMs: startError))
        Log.shared.write("song change reason=exact track=\(jump.track.key) from=file")
        Log.shared.write("jump swapped heard=\(start != nil) waitMs=\(Int((fadeBegan - jump.lastTap) * 1000)) silenceMs=\(silence.map { String(Int($0)) } ?? "-") startErrMs=\(Int(startError)) loadMs=\(Int(jump.loadMs)) primeMs=\(Int(jump.primeMs))")
        syncPreload(force: true)
        startPrefetch()
        publishNowPlaying()
        objectWillChange.send()      // lets the progress bar show the new spot
        scheduleAutoMix()
        refreshMixCountdown()
        AppServices.stem?.positionChanged()
        guard start != nil else { return }
        // Safety net: the new player must really be playing a moment from now.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self = self, self.player === spare, spare.currentItem === item, self.isPlaying, spare.rate == 0 else { return }
            Log.shared.write("jump recover")
            self.startPlaying(spare)
        }
    }

    // MARK: audio session, calls, headphones

    // Skipped when the session is already active with our category: setCategory + setActive run
    // on the main thread and can hang it (iOS logs "Hang Risk"), and this is called on every song
    // start. It runs again after an interruption begins or when AudioSessionPolicy.apply()
    // (recording) changed the category.
    private func activateSession() {
        if sessionActive && sessionGeneration == AudioSessionPolicy.generation { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try AudioSessionPolicy.setCategory(session)
            try session.setActive(true)
            sessionActive = true
            sessionGeneration = AudioSessionPolicy.generation
        } catch {
            Log.shared.write("audio session error \((error as NSError).code)")
        }
    }

    // A call, Siri or an alarm takes the audio: pause now, and carry on afterwards only
    // when iOS says we should (and we were playing when it started). When we are already
    // paused nothing is touched: the lock screen info and the audio session stay as they are.
    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            let reasonRaw = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
            let suspended = note.userInfo?[AVAudioSessionInterruptionWasSuspendedKey] as? Bool
            sessionActive = false
            Log.shared.write("interruption began, reason=\(PlayerModel.name(ofInterruptionReason: reasonRaw)) "
                             + "wasSuspended=\(suspended.map { String($0) } ?? "n/a") playing=\(isPlaying)")
            // An AirPod pulled out is reported as an interruption that never ends. It is not a call:
            // it must not block play, or the music coming back when the headphones do.
            guard InterruptionRules.isRealInterruption(reasonRaw: reasonRaw) else {
                if isPlaying || fadeOutTask != nil { pause(soft: false) }
                return
            }
            inInterruption = true
            resumeAfterInterruption = isPlaying
            if isPlaying || fadeOutTask != nil { pause(soft: false) }
        case .ended:
            inInterruption = false
            let optionValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionValue).contains(.shouldResume)
            Log.shared.write("interruption ended, shouldResume=\(shouldResume), wasPlaying=\(resumeAfterInterruption)")
            if shouldResume && resumeAfterInterruption { play() }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    private static func name(ofInterruptionReason raw: UInt?) -> String {
        switch raw {
        case nil: return "n/a"
        case 0: return "default"
        case 1: return "appWasSuspended"
        case 2: return "builtInMicMuted"
        case 4: return "routeDisconnected"
        default: return "other(\(raw ?? 0))"
        }
    }

    // Headphones or a Bluetooth speaker disappeared: pause (never blast the phone speaker).
    // The lock screen info and the audio session stay as they are, so the play button on
    // the headphones (or the lock screen) can start the music again.
    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }
        Log.shared.write("route change reason=\(PlayerModel.name(of: reason)) now=\(outputs.joined(separator: ",")) playing=\(isPlaying)")
        if reason == .oldDeviceUnavailable && (isPlaying || player.rate > 0) {
            Log.shared.write("audio device unplugged, pausing")
            pause(soft: false)
        }
        if reason == .newDeviceAvailable { resumeForNewDevice() }
    }

    // Headphones, AirPods or a car connected: carry on with the music if it was paused only a moment ago.
    // Never during a call, and never over someone else's audio.
    private func resumeForNewDevice() {
        let session = AVAudioSession.sharedInstance()
        guard !inInterruption, !session.isOtherAudioPlaying else { return }
        let external = session.currentRoute.outputs.contains {
            $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver
        }
        guard external else { return }
        let enabled = UserDefaults.standard.object(forKey: QuickWinKeys.headphonesPlay) as? Bool ?? true
        guard HeadphonesRules.shouldResume(enabled: enabled, lastPause: lastPausedAt, now: Date(),
                                           hasSong: hasSong, isPlaying: isPlaying) else { return }
        Log.shared.write("headphones connected, resuming")
        play()
    }

    private static func name(of reason: AVAudioSession.RouteChangeReason) -> String {
        switch reason {
        case .newDeviceAvailable: return "newDevice"
        case .oldDeviceUnavailable: return "oldDeviceGone"
        case .categoryChange: return "categoryChange"
        case .override: return "override"
        case .wakeFromSleep: return "wake"
        case .noSuitableRouteForCategory: return "noRoute"
        case .routeConfigurationChange: return "configChange"
        default: return "unknown"
        }
    }

    // MARK: lock screen and Control Center

    // iOS may call these handlers from any thread, so they are built in a plain (non
    // main-actor) function and only hop to the main thread to do the work. Closures made
    // inside this main-actor class would trap when iOS calls them from another thread.
    nonisolated private static func installRemoteCommands(for model: PlayerModel) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = true
        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = "Like"
        center.changeShuffleModeCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true

        center.likeCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("like"); model?.toggleLikeOfCurrent() }
            return .success
        }
        center.changeShuffleModeCommand.addTarget { [weak model] event in
            guard let change = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let on = change.shuffleType != .off
            Task { @MainActor in model?.remote("shuffle"); model?.setShuffle(on) }
            return .success
        }
        center.changeRepeatModeCommand.addTarget { [weak model] event in
            guard let change = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let mode: RepeatMode
            switch change.repeatType {
            case .off: mode = .off
            case .one: mode = .one
            default: mode = .all
            }
            Task { @MainActor in model?.remote("repeat"); model?.setRepeat(mode) }
            return .success
        }

        center.playCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("play"); model?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("pause"); model?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("toggle"); model?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("next"); model?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak model] _ in
            Task { @MainActor in model?.remote("previous"); model?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak model] event in
            guard let moved = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = moved.positionTime
            Task { @MainActor in model?.remote("seek"); model?.seek(to: seconds) }
            return .success
        }
    }

    // The heart on the lock screen or Control Center.
    private func toggleLikeOfCurrent() {
        guard let track = currentTrack else { return }
        listening?.toggleLike(track)
    }

    func setShuffle(_ on: Bool) {
        guard on != queue.isShuffled, hasSong else { return }
        toggleShuffle()
    }

    func setRepeat(_ mode: RepeatMode) {
        guard mode != queue.repeatMode, hasSong else { return }
        queue.repeatMode = mode
        queueEdited()
    }

    // Log line for a lock screen / headphone button press.
    private func remote(_ name: String) {
        Log.shared.write("remote command \(name)")
    }

    // The lock screen cover. Built here (not inside the main-actor class) because iOS asks
    // for the picture from a background thread; the handler only hands back the image.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // Writes the lock screen info. Called when something changes (song, play/pause, seek),
    // never on a timer: iOS works out the moving progress bar from the elapsed time and rate.
    private func publishNowPlaying() {
        let center = MPRemoteCommandCenter.shared()
        let state = LockScreenState.make(queue: queue)
        center.nextTrackCommand.isEnabled = state.canGoNext
        center.previousTrackCommand.isEnabled = state.canGoPrevious
        center.changeShuffleModeCommand.currentShuffleType = state.shuffle ? .items : .off
        switch state.repeatMode {
        case .off: center.changeRepeatModeCommand.currentRepeatType = .off
        case .one: center.changeRepeatModeCommand.currentRepeatType = .one
        case .all: center.changeRepeatModeCommand.currentRepeatType = .all
        }
        if let track = currentTrack { center.likeCommand.isActive = listening?.isLiked(track) ?? false }

        // Only `stopEverything` clears the lock screen info; pausing never does.
        guard let track = currentTrack else { return }
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.shownArtist
        info[MPMediaItemPropertyAlbumTitle] = track.album
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed()
        let speed = self.speed
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? speed : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = speed
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = state.queueIndex
        info[MPNowPlayingInfoPropertyPlaybackQueueCount] = state.queueCount
        if artworkKey == coverKey(track), let artwork = artwork {
            info[MPMediaItemPropertyArtwork] = artwork
            for (key, value) in animatedArtwork { info[key] = value }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        persistSession(track: track)
        // Widgets and the Live Activity: this does nothing unless the song or play/pause changed.
        WidgetSync.shared.nowPlaying(track: track, isPlaying: isPlaying, elapsed: elapsed(), duration: duration,
                                     server: app.server, isFake: app.isFake, speed: speed)
    }

    // MARK: remembering the session, and the background

    // Saves the queue (only when it changed) and, while paused, the spot in the song, so a launch after
    // iOS closed the app can bring them back. No timers: this runs when something else changed.
    private func persistSession(track: Track) {
        guard !app.isFake else { return }
        let signature = PlaybackSnapshotRules.signature(of: queue)
        if signature != lastSnapshotSignature, let snapshot = PlaybackSnapshotRules.make(from: queue) {
            lastSnapshotSignature = signature
            let store = snapshotStore
            Task.detached(priority: .utility) { store.save(snapshot) }
        }
        if !isPlaying { snapshotStore.savePosition(elapsed(), trackKey: track.key) }
    }

    // After a launch: the last queue, song and spot are ready, paused. Play (app, lock screen, AirPods)
    // then loads the song at that spot.
    private func restoreLastSession() {
        guard !app.isFake, !hasSong, let snapshot = snapshotStore.load(),
              let restored = PlaybackSnapshotRules.queue(from: snapshot), let current = restored.current else { return }
        let saved = snapshotStore.loadPosition()
        queue = restored
        resetAutoplay()
        savedPosition = PlaybackSnapshotRules.resumePosition(saved: saved.seconds, savedKey: saved.trackKey,
                                                             trackKey: current.track.key,
                                                             durationMs: current.track.durationMs)
        lastSnapshotSignature = PlaybackSnapshotRules.signature(of: restored)
        isPlaying = false
        // Only the category (no activation): other apps' audio is not interrupted by a restore.
        try? AudioSessionPolicy.setCategory()
        Log.shared.write("restored last session songs=\(restored.items.count) at=\(Int(savedPosition))s paused")
        publishNowPlaying()
        loadArtwork()
    }

    // The app went to the background. Writes the spot, logs the memory use, and (when paused) gives the
    // next song, blend and extras back (the paused song stays loaded).
    func appWentToBackground() {
        let released = BackgroundRelease.shouldFreeExtras(isPlaying: isPlaying, isFadingOut: fadeOutTask != nil,
                                                          hasItem: player.currentItem != nil, hasSong: hasSong,
                                                          appActive: false)
        Log.shared.write("background memoryMB=\(MemoryUse.footprintMB()) playing=\(isPlaying) releasing=\(released)")
        guard let track = currentTrack else { return }
        snapshotStore.savePosition(elapsed(), trackKey: track.key)
        if released { freePausedExtras() }
    }

    // A pause that happens while the app is already in the background (the AirPod case): free the same things.
    private func freeExtrasIfInBackground() {
        guard UIApplication.shared.applicationState == .background else { return }
        freePausedExtras()
    }

    // Gives up what can be rebuilt while paused: the lined-up blend, the queued next songs, the prefetch and
    // the covers held in memory. The song itself stays loaded (paused, same spot), so the lock screen keeps it
    // and play carries on at once; play lines the next song and the blend up again.
    private func freePausedExtras() {
        guard BackgroundRelease.shouldFreeExtras(isPlaying: isPlaying, isFadingOut: fadeOutTask != nil,
                                                 hasItem: player.currentItem != nil, hasSong: hasSong,
                                                 appActive: false) else { return }
        if exactJump != nil { giveUpExactJump(reason: "background") }
        resetBlend()
        removeStreamMark()
        forgetQueued()
        removeQueuedExtras()
        tidyTokens()
        prefetchTask?.cancel()
        prefetchTask = nil
        CoverStore.shared.trimMemory()
        extrasFreed = true
        Log.shared.write("paused extras freed memoryMB=\(MemoryUse.footprintMB())")
    }

    // One cover per album picture: songs of the same album share it, so it is not loaded again.
    private func coverKey(_ track: Track) -> String {
        return track.albumKey + "|" + (track.thumb ?? "")
    }

    // Fetches the big cover for the lock screen (about 1400 px, decoded off the main thread).
    // Only the current album's picture is kept. The still cover is published first. On iOS 26 the
    // moving Apple Music cover is then prepared (video downloaded once per album, cached) and
    // attached with a second publish; the entries are built once and reused for every later write.
    private func loadArtwork() {
        guard !app.isFake, let track = currentTrack, let thumb = track.thumb,
              let server = app.server, artworkKey != coverKey(track) else { return }
        let wanted = coverKey(track)
        Task { [weak self] in
            let image = await LockScreenStill.load(thumb: thumb, server: server)
            guard let self = self, let image = image,
                  let now = self.currentTrack, self.coverKey(now) == wanted else { return }
            self.artwork = PlayerModel.makeArtwork(image)
            self.animatedArtwork = [:]
            self.artworkKey = wanted
            self.publishNowPlaying()
            guard #available(iOS 26.0, *) else {
                Log.shared.write("lock art motion offered=none ios=\(UIDevice.current.systemVersion) (needs iOS 26)")
                return
            }
            let entries = await LockScreenMotion.prepare(
                albumKey: track.albumKey, artist: track.artist.isEmpty ? track.trackArtist : track.artist,
                album: track.album, still: image, network: self.app.network.state)
            // Only if the same album is still playing.
            guard !entries.isEmpty, let current = self.currentTrack, self.coverKey(current) == wanted else { return }
            self.animatedArtwork = entries
            self.publishNowPlaying()
        }
    }
}

// Lets only the first of two callers through (a preroll that finishes, or the time limit that hits first).
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}
