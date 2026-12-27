import Foundation
import Combine

// Batch 9c (B1): friends and what they play now, and sending what I play (presence).
// - The friend list: GET following + GET activity, merged into `friends` (playing first, then by name).
// - Polls activity every 30 s only while the Friends shelf is on screen AND the app is active (shelfVisible / appActiveChanged).
// - Presence: while signed in and Batch9Keys.friendsShare is on, sends the current song when it changes or starts playing,
//   null when playback pauses or stops, and again every 100 s while playing (the server forgets it after 120 s).
//   One sleeping Task, nothing runs while paused and idle. Listens for .friendsShareChanged (Settings) -> setShareActivity,
//   and sends null at once when sharing is turned off.
@MainActor
final class FriendsModel: ObservableObject {
    @Published private(set) var friends: [FriendRow] = []
    @Published private(set) var message: String?
    @Published private(set) var busy = false

    let isFake: Bool
    private let service: FriendsService
    private weak var player: PlayerModel?
    private let isSignedIn: () -> Bool

    // Polling state: one sleeping Task, alive only while the shelf is visible and the app is active.
    private var shelfOn = false
    private var appActive = true
    private var pollTask: Task<Void, Never>?
    private var backoffUntil = Date.distantPast
    private var messageIsFromRefresh = false

    // Presence state: what the server last heard ("" = nothing / null), and the one refresh Task.
    private var sentKey = ""
    private var presenceTask: Task<Void, Never>?
    private var watchers: Set<AnyCancellable> = []

    init(service: FriendsService, player: PlayerModel, isFake: Bool = false, isSignedIn: @escaping () -> Bool) {
        self.service = service
        self.player = player
        self.isFake = isFake
        self.isSignedIn = isSignedIn
        watchPlayer(player)
        NotificationCenter.default.publisher(for: .friendsShareChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let on = note.object as? Bool else { return }
                self?.shareChanged(on)
            }
            .store(in: &watchers)
    }

    deinit {
        pollTask?.cancel()
        presenceTask?.cancel()
    }

    var canUse: Bool { isFake || isSignedIn() }

    // MARK: - Friend list

    func refresh() async {
        guard canUse else { friends = []; return }
        do {
            async let followed = service.following()
            async let active = service.friendsActivity()
            let names = try await followed
            let now = try await active
            var playingBy: [String: FriendPlaying] = [:]
            for item in now { if let song = item.playing { playingBy[item.user.lowercased()] = song } }
            friends = Self.merge(names: names, playing: playingBy)
            // The Home shelf refreshes on its own: it must not wipe the answer to an add ("No one is called x").
            if messageIsFromRefresh { clearMessage() }
        } catch {
            noteFailure(error)
            messageIsFromRefresh = true
        }
    }

    // Playing friends first, then by name (case-blind).
    nonisolated static func merge(names: [FriendName], playing: [String: FriendPlaying]) -> [FriendRow] {
        let rows = names.map { FriendRow(username: $0.username, playing: playing[$0.username.lowercased()]) }
        return rows.sorted { a, b in
            if (a.playing != nil) != (b.playing != nil) { return a.playing != nil }
            return a.username.lowercased() < b.username.lowercased()
        }
    }

    func clearMessage() {
        message = nil
        messageIsFromRefresh = false
    }

    private func noteFailure(_ error: Error) {
        messageIsFromRefresh = false
        if let known = error as? GufyError {
            if known == .tooManyTries { backoffUntil = Date().addingTimeInterval(120) }
            message = known.message
        } else {
            message = "Something went wrong. Try again."
        }
    }

    /// Follows `username` (trimmed). False + `message` on failure ("No one is called x", "That's you").
    func add(username: String) async -> Bool {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, canUse else { return false }
        busy = true
        clearMessage()
        defer { busy = false }
        do {
            try await service.follow(username: name)
        } catch {
            messageIsFromRefresh = false
            if let known = error as? GufyError, known == .server(404) {
                message = "No one is called \(name)"
            } else if let known = error as? GufyError, known == .server(422) {
                message = "That's you"
            } else {
                noteFailure(error)
            }
            return false
        }
        await refresh()
        return true
    }

    func remove(username: String) async {
        do {
            try await service.unfollow(username: username)
            friends.removeAll { $0.username.lowercased() == username.lowercased() }
        } catch {
            noteFailure(error)
        }
    }

    // MARK: - Polling

    func shelfVisible(_ visible: Bool) {
        shelfOn = visible
        updatePolling()
    }

    func appActiveChanged(_ active: Bool) {
        appActive = active
        updatePolling()
        if active { presenceCheck() }
    }

    private func updatePolling() {
        if shelfOn && appActive && canUse {
            guard pollTask == nil else { return }
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    if Date() >= self.backoffUntil { await self.refresh() }
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                }
            }
        } else {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    // MARK: - Presence (what I play)

    private var shareOn: Bool {
        let stored = UserDefaults.standard.object(forKey: Batch9Keys.friendsShare) as? Bool
        return stored ?? Batch9Keys.friendsShareDefault
    }

    // Watch the player: the song and the play/pause state. `@Published` fires before the value is set, so hop one step first.
    private func watchPlayer(_ player: PlayerModel) {
        player.$isPlaying.dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.presenceCheck() }
        }.store(in: &watchers)
        player.$queue.dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.presenceCheck() }
        }.store(in: &watchers)
    }

    private func shareChanged(_ on: Bool) {
        guard isSignedIn() else { return }
        let service = self.service
        Task { try? await service.setShareActivity(on) }
        if on {
            presenceCheck()
        } else {
            presenceTask?.cancel()
            presenceTask = nil
            sentKey = ""
            Task { _ = try? await service.sendPresence(nil) }
        }
    }

    // Sends the current song (or null) when it differs from what the server last heard.
    private func presenceCheck() {
        guard let player, canUse, isSignedIn() || isFake, shareOn else { return }
        let track = player.isPlaying ? player.currentTrack : nil
        let key = track?.key ?? ""
        guard key != sentKey else { return }
        sentKey = key
        send(track.map { Self.playing(from: $0, elapsed: player.elapsed()) })
        presenceTask?.cancel()
        presenceTask = nil
        if track != nil { startRefreshLoop() }
    }

    private func send(_ playing: FriendPlaying?) {
        let service = self.service
        Task { [weak self] in
            do { _ = try await service.sendPresence(playing) }
            catch { if let known = error as? GufyError, known == .tooManyTries { self?.backoffUntil = Date().addingTimeInterval(120) } }
        }
    }

    // While a song plays: wait 100 s, send it again, repeat. Stops when playback stops (presenceCheck cancels it).
    private func startRefreshLoop() {
        presenceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000_000)
                guard !Task.isCancelled, let self, let player = self.player, self.shareOn,
                      player.isPlaying, let track = player.currentTrack else { return }
                self.send(Self.playing(from: track, elapsed: player.elapsed()))
            }
        }
    }

    nonisolated static func clipped(_ text: String) -> String { String(text.prefix(200)) }

    nonisolated static func playing(from track: Track, elapsed: Double, now: Date = Date()) -> FriendPlaying {
        let seconds = (track.durationMs ?? 0) / 1000
        return FriendPlaying(
            title: clipped(track.title),
            artist: clipped(track.shownArtist),
            album: track.album.isEmpty ? nil : clipped(track.album),
            startedAt: Int64(now.timeIntervalSince1970 - elapsed),
            duration: (1...21600).contains(seconds) ? seconds : nil)
    }
}
