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
// - Songs are downloaded whole, in one burst (the next two ahead), into the song cache.
//   If the song to play is not on disk yet it is streamed instead.
// - Battery: nothing here runs on a timer. The progress bar asks `elapsed()` only while it
//   is on screen, and the lock screen info is written only when something changes.
@MainActor
final class PlayerModel: ObservableObject {
    @Published private(set) var queue = PlayQueue()
    @Published private(set) var isPlaying = false
    @Published private(set) var errorMessage: String?

    var currentTrack: Track? { queue.current?.track }
    var hasSong: Bool { queue.current != nil }

    private let app: AppModel
    private let player = AVQueuePlayer()
    private let cache = SongCache(folder: SongCache.defaultFolder())
    private let fakeFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("faketones", isDirectory: true)

    // Every AVPlayerItem gets a number, so a change of song can be told apart from my own edits.
    private var tokens: [ObjectIdentifier: Int] = [:]
    private var watchers: [ObjectIdentifier: AnyCancellable] = [:]
    private var tokenCounter = 0
    private var nextToken: Int?          // the number of the song queued after the current one
    private var nextQueueID: Int?        // which queue place that queued song is
    private var prefetchTask: Task<Void, Never>?
    private var failuresInARow = 0
    private var resumeAfterInterruption = false
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?
    private var bag = Set<AnyCancellable>()

    init(app: AppModel) {
        self.app = app
        setUpRemoteCommands()

        // The song changes by itself when the player moves on to the queued item.
        player.publisher(for: \.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.currentItemChanged() }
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
                guard let self = self, phase != .ready, self.hasSong else { return }
                self.stopEverything(clearFiles: phase == .signedOut)
            }
            .store(in: &bag)
    }

    // MARK: what the screens call

    // Play `tracks` starting at `index`. Shuffle and repeat stay as the user left them.
    func play(tracks: [Track], from index: Int) {
        guard tracks.indices.contains(index) else { return }
        var fresh = PlayQueue.start(tracks: tracks, from: index, shuffle: queue.isShuffled)
        fresh.repeatMode = queue.repeatMode
        queue = fresh
        failuresInARow = 0
        loadCurrent(play: true)
    }

    func play() {
        guard hasSong else { return }
        if player.currentItem == nil {
            loadCurrent(play: true)
            return
        }
        activateSession()
        player.play()
        isPlaying = true
        publishNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        publishNowPlaying()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func next() {
        guard queue.next() else { return }
        loadCurrent(play: true)
    }

    // Restarts the song when it is more than 3 seconds in, else goes to the one before.
    func previous() {
        guard hasSong else { return }
        if elapsed() > 3 || !queue.previous() {
            seek(to: 0)
            return
        }
        loadCurrent(play: true)
    }

    func jump(toQueueID id: Int) {
        guard queue.jump(toID: id) else { return }
        loadCurrent(play: true)
    }

    func seek(to seconds: Double) {
        guard player.currentItem != nil else { return }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target) { [weak self] _ in
            Task { @MainActor in
                self?.publishNowPlaying()
                self?.objectWillChange.send()   // lets the progress bar show the new spot
            }
        }
        publishNowPlaying()
    }

    func toggleShuffle() {
        queue.setShuffle(!queue.isShuffled)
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

    func removeUpcoming(atOffsets offsets: IndexSet) {
        queue.removeUpcoming(atOffsets: offsets)
        queueEdited()
    }

    // Seconds into the current song. The progress bar asks for this only while it is on screen.
    func elapsed() -> Double {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }

    // Length of the current song in seconds (from the library listing).
    var duration: Double {
        return Double(currentTrack?.durationMs ?? 0) / 1000.0
    }

    // MARK: loading songs into the player

    // Starts the queue's current song from the beginning.
    private func loadCurrent(play shouldPlay: Bool) {
        guard let current = queue.current else { return }
        player.removeAllItems()
        tokens.removeAll()
        watchers.removeAll()
        nextToken = nil
        nextQueueID = nil
        errorMessage = nil

        let url: URL
        let how: String
        if let file = readyFile(for: current.track) {
            url = file
            how = "file"
        } else if let stream = streamURL(for: current.track) {
            url = stream
            how = "stream"
        } else {
            errorMessage = "Could not find this song on the server."
            isPlaying = false
            publishNowPlaying()
            return
        }
        player.insert(makeItem(url: url).item, after: nil)
        if shouldPlay {
            activateSession()
            player.play()
        } else {
            player.pause()
        }
        isPlaying = shouldPlay
        Log.shared.write("play song \(current.track.key) from \(how)")
        syncPreload(force: true)
        startPrefetch()
        publishNowPlaying()
        loadArtwork()
    }

    private func makeItem(url: URL) -> (item: AVPlayerItem, token: Int) {
        let item = AVPlayerItem(url: url)
        tokenCounter += 1
        let key = ObjectIdentifier(item)
        tokens[key] = tokenCounter
        watchers[key] = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                if status == .failed, let item = item { self?.itemFailed(item) }
            }
        return (item, tokenCounter)
    }

    // Keeps "the song after this one" in the AVQueuePlayer right. It is only added when its
    // file is on disk, so the change between songs never waits for the network.
    private func syncPreload(force: Bool) {
        guard player.currentItem != nil else { return }
        let upcoming = queue.itemAfterEnd()
        if !force, nextToken != nil, nextQueueID == upcoming?.id { return }
        for extra in player.items().dropFirst() { player.remove(extra) }
        nextToken = nil
        nextQueueID = nil
        tidyTokens()
        guard let upcoming = upcoming, let file = readyFile(for: upcoming.track) else { return }
        let made = makeItem(url: file)
        player.insert(made.item, after: player.items().last)
        nextToken = made.token
        nextQueueID = upcoming.id
    }

    private func tidyTokens() {
        let alive = Set(player.items().map { ObjectIdentifier($0) })
        tokens = tokens.filter { alive.contains($0.key) }
        watchers = watchers.filter { alive.contains($0.key) }
    }

    // The queue changed (shuffle, repeat, moved or removed songs).
    private func queueEdited() {
        syncPreload(force: true)
        startPrefetch()
        publishNowPlaying()
    }

    // The AVQueuePlayer moved to another song, or ran out of songs.
    private func currentItemChanged() {
        guard let item = player.currentItem else {
            queueRanOut()
            return
        }
        guard let token = tokens[ObjectIdentifier(item)], token == nextToken else { return }
        // The queued song started by itself: the queue moves on too.
        queue.advanceAfterEnd()
        nextToken = nil
        nextQueueID = nil
        failuresInARow = 0
        tidyTokens()
        syncPreload(force: false)
        startPrefetch()
        publishNowPlaying()
        loadArtwork()
    }

    // Nothing left in the player. Either the last song finished, or the next song was not
    // on disk in time (then it is streamed).
    private func queueRanOut() {
        guard isPlaying, hasSong else { return }
        if queue.itemAfterEnd() != nil {
            queue.advanceAfterEnd()
            loadCurrent(play: true)
        } else {
            // The queue is finished: show the last song, stopped at the start.
            loadCurrent(play: false)
        }
    }

    private func itemFailed(_ item: AVPlayerItem) {
        guard item === player.currentItem else { return }
        let error = item.error as NSError?
        Log.shared.write("song failed to load (\(error?.domain ?? "?") \(error?.code ?? 0))")
        failuresInARow += 1
        errorMessage = "Could not play this song."
        // Skip to the next song, but never in a long row of failures (and not in the fake demo).
        if !app.isFake, failuresInARow < 3, queue.next() {
            loadCurrent(play: true)
            errorMessage = "Could not play the last song, skipped it."
        } else {
            pause()
        }
    }

    // MARK: files and addresses

    private func variantNow() -> PlaybackVariant {
        return PlaybackQuality.saved().variant(on: app.network.state)
    }

    private func source(for track: Track, variant: PlaybackVariant) -> PlaybackSource? {
        guard let server = app.server else { return nil }
        return PlaybackSource.make(server: server, track: track, variant: variant, clientID: app.plexClientID)
    }

    // The song's file when it is on disk. An original file is good whatever the quality
    // setting is now; the smaller version only counts when it is what we want.
    private func readyFile(for track: Track) -> URL? {
        if app.isFake { return FakeTone.file(for: track, in: fakeFolder) }
        if let original = source(for: track, variant: .original),
           let file = cache.existingFile(for: original) {
            return file
        }
        let wanted = variantNow()
        if wanted != .original, let small = source(for: track, variant: wanted),
           let file = cache.existingFile(for: small) {
            return file
        }
        return nil
    }

    private func streamURL(for track: Track) -> URL? {
        return source(for: track, variant: variantNow())?.streamURL
    }

    // Downloads the next two songs, one after the other (short bursts, then the radio sleeps).
    private func startPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        guard !app.isFake, app.network.state.isOnline else { return }
        let variant = variantNow()
        let tracks = queue.songsToFetch(count: 2)
        let wanted = Set(tracks.compactMap { source(for: $0, variant: variant)?.cacheKey })
        cache.cancelDownloads(keeping: wanted)
        guard !tracks.isEmpty else { return }
        prefetchTask = Task { [weak self] in
            for track in tracks {
                guard let self = self, !Task.isCancelled else { return }
                if self.readyFile(for: track) != nil { continue }
                guard let source = self.source(for: track, variant: variant) else { continue }
                do {
                    _ = try await self.cache.fetch(source)
                } catch {
                    if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
                    let info = error as NSError
                    Log.shared.write("song download failed (\(info.domain) \(info.code))")
                    continue
                }
                if Task.isCancelled { return }
                self.syncPreload(force: false)
                self.cache.trim(protecting: self.protectedKeys())
            }
        }
    }

    // Cache names of the song playing and the next ones (never deleted to make room).
    private func protectedKeys() -> Set<String> {
        var keys = Set<String>()
        let tracks = [currentTrack].compactMap { $0 } + queue.songsToFetch(count: 2)
        for track in tracks {
            for variant in [PlaybackVariant.original, variantNow()] {
                if let found = source(for: track, variant: variant) { keys.insert(found.cacheKey) }
            }
        }
        return keys
    }

    private func stopEverything(clearFiles: Bool) {
        prefetchTask?.cancel()
        prefetchTask = nil
        player.pause()
        player.removeAllItems()
        tokens.removeAll()
        watchers.removeAll()
        nextToken = nil
        nextQueueID = nil
        queue = PlayQueue()
        isPlaying = false
        errorMessage = nil
        artwork = nil
        artworkKey = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        cache.cancelDownloads(keeping: [])
        if clearFiles { cache.clear() }
    }

    // MARK: audio session, calls, headphones

    private func activateSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
        } catch {
            Log.shared.write("audio session error \((error as NSError).code)")
        }
    }

    // A call, Siri or an alarm takes the audio: pause now, and carry on afterwards only
    // when iOS says we should (and we were playing when it started).
    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            resumeAfterInterruption = isPlaying
            Log.shared.write("interruption began")
            if isPlaying { pause() }
        case .ended:
            let optionValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionValue).contains(.shouldResume)
            Log.shared.write("interruption ended, shouldResume=\(shouldResume)")
            if shouldResume && resumeAfterInterruption { play() }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    // Headphones or a Bluetooth speaker disappeared: pause (never blast the phone speaker).
    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable && isPlaying {
            Log.shared.write("audio device unplugged, pausing")
            pause()
        }
    }

    // MARK: lock screen and Control Center

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let moved = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = moved.positionTime
            Task { @MainActor in self?.seek(to: seconds) }
            return .success
        }
    }

    // Writes the lock screen info. Called when something changes (song, play/pause, seek),
    // never on a timer: iOS works out the moving progress bar from the elapsed time and rate.
    private func publishNowPlaying() {
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = queue.canGoNext
        center.previousTrackCommand.isEnabled = hasSong

        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.shownArtist
        info[MPMediaItemPropertyAlbumTitle] = track.album
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed()
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        if artworkKey == track.key, let artwork = artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // Fetches the cover for the lock screen (from the picture cache when it is there).
    private func loadArtwork() {
        guard !app.isFake, let track = currentTrack, let thumb = track.thumb,
              let server = app.server, artworkKey != track.key else { return }
        Task { [weak self] in
            let image = await CoverStore.shared.image(thumb: thumb, side: 600, server: server)
            guard let self = self, let image = image, self.currentTrack?.key == track.key else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.artworkKey = track.key
            self.publishNowPlaying()
        }
    }
}
