import Foundation
import Combine

// Batch 9c (B2): Listen along. See DESIGN.md "Friends (phase 12 batch 9c)" and ListenAlongMath for the sums.
// Host: startSharing() makes a together session (or reuses the party's when PartyModel is hosting; the party then keeps
//   sending updates) and sends the song, position and play state on every change and every 10 s while playing.
// Listener: join(code:) polls GET ?since= every 2 s while listening (also in the background, as audio plays), plays the
//   host's song from its own library (ImportMatch), copies play/pause (but the listener's own pause is kept until they press play), seeks when ListenAlongMath.needsSeek says so.
//   Song not in the library: "Not in your library", paused until the host's next song.
// Both: react(_:) sends a reaction; others' fresh reactions are queued for ReactionOverlay, delayed to the beat.
//
// Speed: the listener plays at the host's speed (HostSpeed works it out; PlayerModel.follow applies it).
// Rules: nothing polls while the role is .none; one loop Task at a time (cancelled on every role change); the host looks
// only while the app is in front; the listener gives up following when the user plays another song themselves.

/// One reaction waiting to float over Now Playing.
struct IncomingReaction: Identifiable, Equatable {
    let id: Int
    let reaction: Reaction
    let from: String
    var mine = false          // the user's own tap (no buzz for it)
    var born = Date()         // the overlay skips reactions that waited too long (Now Playing was closed)
}

/// What the listener has applied so far (kept between ticks).
struct ListenState: Equatable {
    var song: PartySong?               // the host's song we last acted on
    var track: Track?                  // our copy of it (nil = not in the library)
    var missing = false
    var firstSeekPending = false
    var lastSeekMs: Int64?             // phone ms of the last seek we did
    var playedWithHost = false         // at the last answer both the host and this phone were playing
    var lastElapsed: Double = 0        // where this phone was then
    var held = false                   // the listener paused: nothing is copied until they press play
}

/// What this phone's player is doing right now.
struct PhoneNow: Equatable {
    var playing: Bool
    var elapsed: Double
    var starting: Bool                 // a song was just started: seeking and resuming wait
    var nowMs: Int64                   // phone ms since 1970
}

/// One thing the listener's tick asks the player to do.
enum ListenAction: Equatable {
    case play(Track)                   // start this song from the beginning
    case resume
    case pause
    case seek(Double)
    case say(String?)                  // set (or clear) the short message
}

@MainActor
final class ListenAlongModel: ObservableObject {
    enum Role: Equatable { case none, host, listener }

    @Published private(set) var role: Role = .none
    @Published private(set) var code: String?
    @Published private(set) var message: String?
    @Published private(set) var hostName: String?
    @Published private(set) var members: [String] = []
    @Published private(set) var songText: String?
    @Published private(set) var missing = false
    @Published private(set) var busy = false
    @Published private(set) var incoming: [IncomingReaction] = []

    let isFake: Bool
    // Seconds between looks (tests make them long and call the tick themselves).
    var listenEvery: TimeInterval = 2
    var hostEvery: TimeInterval = 4
    var updateEvery: TimeInterval = 10

    private let service: ListenAlongService
    private weak var player: PlayerModel?
    private weak var party: PartyModel?
    private let tracks: () -> [Track]
    private let isSignedIn: () -> Bool
    private let myName: () -> String?

    // Shared state.
    private var loop: Task<Void, Never>?
    private var session = 0                   // bumped on every start/stop, so an old tick can't touch a new session
    private var appActive = true
    private var lastLineId = 0
    private var shownIDs = Set<Int>()
    private var localReactionID = 0           // own reactions get ids -1, -2, ...
    // Listener state.
    private var state = ListenState()
    private var startedKey: String?           // the song we started (at first: what played at joining); another current song means the user took over
    private var hostSpeed = HostSpeed()
    private var clockSamples: [(offset: Int64, rtt: Int64)] = []
    private var failures = 0
    private var index: ImportMatch.Index?
    private var indexCount = -1
    // Host state.
    private var ownsSession = false           // we made the session (so we end it); false = the party's own
    private var lastSent: SentUpdate?
    private var sending = false
    private var resend = false
    private var watchers = Set<AnyCancellable>()

    private struct SentUpdate {
        let key: String?
        let playing: Bool
        let position: Double
        let at: Date
    }

    init(service: ListenAlongService, player: PlayerModel, party: PartyModel, isFake: Bool = false,
         tracks: @escaping () -> [Track], isSignedIn: @escaping () -> Bool, myName: @escaping () -> String?) {
        self.service = service
        self.player = player
        self.party = party
        self.isFake = isFake
        self.tracks = tracks
        self.isSignedIn = isSignedIn
        self.myName = myName
    }

    var canUse: Bool { isFake || isSignedIn() }

    var shareURL: URL? { code.map { ListenLink.url(code: $0) } }

    /// The people who listen (members without me).
    var listeners: [String] {
        let me = (myName() ?? "").lowercased()
        return members.filter { $0.lowercased() != me }
    }

    func clearMessage() { message = nil }

    private static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func friendly(_ error: Error) -> String {
        if let known = error as? GufyError {
            switch known {
            case .server(404): return "That session is gone."
            case .server(403): return "You can't do that in this session."
            default: return known.message
            }
        }
        return "Something went wrong. Try again."
    }

    // MARK: starting and stopping

    // Forgets the old session and starts a fresh generation.
    private func resetSession() {
        loop?.cancel()
        loop = nil
        watchers.removeAll()
        session += 1
        code = nil
        hostName = nil
        members = []
        songText = nil
        missing = false
        lastLineId = 0
        shownIDs = []
        state = ListenState()
        startedKey = nil
        hostSpeed.reset()
        player?.follow(speed: nil)     // the user's own speed again
        clockSamples = []
        failures = 0
        ownsSession = false
        lastSent = nil
        sending = false
        resend = false
    }

    // MARK: host

    func startSharing() async {
        guard canUse, !busy else { return }
        if role == .host { return }
        if role == .listener { leave() }
        busy = true
        message = nil
        defer { busy = false }
        // The party is already hosting: share its session. The party keeps sending updates and owns the session's end.
        if let party, party.isHosting, let partyCode = party.code {
            resetSession()
            code = partyCode
            ownsSession = false
            role = .host
            startLoop()
            return
        }
        do {
            let made = try await service.togetherStart()
            guard role == .none else { return }
            resetSession()
            code = made.code
            hostName = made.hostName
            ownsSession = true
            role = .host
            watchPlayer()
            startLoop()
        } catch {
            message = friendly(error)
        }
    }

    func stopSharing() async {
        guard role == .host, let ending = code else { return }
        let owned = ownsSession
        resetSession()
        role = .none
        if owned {
            do { try await service.togetherEnd(code: ending) } catch { message = friendly(error) }
        }
    }

    // The host's phone changed what it plays: tell the server now, even with the app in the background.
    private func watchPlayer() {
        guard let player, ownsSession else { return }
        let nudge: () -> Void = { [weak self] in
            // Hop once so the player has finished changing before it is read.
            Task { @MainActor [weak self] in await self?.sendIfOwning() }
        }
        player.$isPlaying.dropFirst().sink { _ in nudge() }.store(in: &watchers)
        player.$queue.map { $0.current?.track.key }.removeDuplicates().dropFirst().sink { _ in nudge() }.store(in: &watchers)
    }

    private func sendIfOwning() async {
        guard role == .host, ownsSession, let code else { return }
        await sendUpdate(code: code, generation: session)
    }

    // Tells the server what plays: when the song, play/pause or the spot (a seek) changed, else at most every `updateEvery` s.
    private func sendUpdate(code: String, generation: Int) async {
        guard let player else { return }
        if sending { resend = true; return }
        sending = true
        defer { if generation == session { sending = false } }
        repeat {
            resend = false
            let track = player.currentTrack
            let playing = player.isPlaying
            let position = player.elapsed()
            let now = Date()
            var due = lastSent == nil
            if let last = lastSent {
                let moved = last.playing ? now.timeIntervalSince(last.at) * player.speed : 0
                if last.key != track?.key || last.playing != playing || abs(position - (last.position + moved)) > 3 {
                    due = true
                } else if playing && now.timeIntervalSince(last.at) >= updateEvery {
                    due = true
                }
            }
            guard due else { return }
            let song = track.map { PartySong(title: $0.title, artist: $0.artist, album: $0.album, durationMs: $0.durationMs) }
            do {
                try await service.togetherUpdate(code: code, song: song, positionMs: Int(position * 1000), playing: playing)
                guard generation == session else { return }
                lastSent = SentUpdate(key: track?.key, playing: playing, position: position, at: now)
            } catch let error as GufyError where error == .server(404) {
                guard generation == session else { return }
                sessionEnded("The session ended")
                return
            } catch {
                guard generation == session else { return }
                message = friendly(error)
                return
            }
        } while resend && generation == session
    }

    // One host tick: send what changed (own session only), then look for members and reactions.
    func hostTick() async {
        guard role == .host, let code else { return }
        let generation = session
        if ownsSession { await sendUpdate(code: code, generation: generation) }
        guard generation == session, role == .host else { return }
        do {
            let seen = try await service.togetherLook(code: code, since: lastLineId)
            guard generation == session else { return }
            guard let seen else { sessionEnded("The session ended"); return }
            members = seen.members
            takeReactions(seen)
        } catch {
            guard generation == session, !Task.isCancelled else { return }
            message = friendly(error)
        }
    }

    // MARK: listener

    // Joins a typed code. True when listening along started.
    func join(code typed: String) async -> Bool {
        guard canUse else { return false }
        guard !busy else { return false }
        guard let wanted = PartyLink.code(typed) else { message = "That is not a session code."; return false }
        if role == .host { await stopSharing() }
        if role == .listener { leave() }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let sent = Self.nowMs()
            let first = try await service.togetherLook(code: wanted, since: 0)
            let received = Self.nowMs()
            guard role == .none else { return false }
            guard let seen = first else { message = "There is no session with that code."; return false }
            if seen.hosting || seen.hostName.lowercased() == (myName() ?? "").lowercased() {
                message = "That is your own session."
                return false
            }
            resetSession()
            code = wanted
            role = .listener
            startedKey = player?.currentTrack?.key
            watchForTakeover()
            apply(seen, sentMs: sent, receivedMs: received)
            startLoop()
            return true
        } catch {
            message = friendly(error)
            return false
        }
    }

    func leave() {
        guard role == .listener else { return }
        resetSession()
        role = .none
        message = nil
    }

    // Gives up following (the song keeps playing). The message says why.
    private func stopFollowing(_ why: String) {
        resetSession()
        role = .none
        message = why
    }

    // The session is gone (the host ended it, or it timed out).
    private func sessionEnded(_ why: String) {
        stopFollowing(why)
    }

    // The user started another song themselves: stop following.
    @discardableResult
    private func stopIfTakenOver() -> Bool {
        guard role == .listener, let current = player?.currentTrack, current.key != startedKey else { return false }
        stopFollowing("Stopped listening along")
        return true
    }

    // Notices that at once (not only at the next tick), so the user's own speed comes back with their song.
    private func watchForTakeover() {
        player?.$queue.map { $0.current?.track.key }.removeDuplicates().dropFirst().sink { [weak self] _ in
            // Hop once so the player has finished changing before it is read.
            Task { @MainActor [weak self] in self?.stopIfTakenOver() }
        }.store(in: &watchers)
    }

    // One listener tick (every 2 s).
    func listenTick() async {
        guard role == .listener, let code, let player else { return }
        let generation = session
        if stopIfTakenOver() { return }
        let sent = Self.nowMs()
        do {
            let seen = try await service.togetherLook(code: code, since: lastLineId)
            guard generation == session, role == .listener else { return }
            let received = Self.nowMs()
            guard let seen else { stopFollowing("The session ended"); return }
            if failures > 0 { message = nil }
            failures = 0
            apply(seen, sentMs: sent, receivedMs: received)
        } catch {
            guard generation == session, !Task.isCancelled, role == .listener else { return }
            failures += 1
            if failures >= 5 {
                stopFollowing("Lost the connection")
            } else {
                message = "Connection problem. Trying again."
            }
        }
    }

    // Takes one answer: clock, song, play state, position, reactions, names.
    private func apply(_ seen: TogetherSeen, sentMs: Int64, receivedMs: Int64) {
        // Clock: keep the sample of the quickest round trip among the last 15.
        clockSamples.append((offset: ListenAlongMath.clockOffset(sentMs: sentMs, receivedMs: receivedMs, serverMs: seen.serverMs),
                             rtt: receivedMs - sentMs))
        if clockSamples.count > 15 { clockSamples.removeFirst() }
        let offset = clockSamples.min(by: { $0.rtt < $1.rtt })?.offset ?? 0

        hostName = seen.hostName
        members = seen.members
        songText = seen.song.map { $0.artist.isEmpty ? $0.title : "\($0.title) - \($0.artist)" }
        takeReactions(seen)

        let songID = seen.song.map { "\($0.title)\n\($0.artist)\n\($0.album)\n\($0.durationMs ?? 0)" } ?? ""
        hostSpeed.saw(song: songID, positionMs: seen.positionMs, atMs: seen.atMs, playing: seen.playing)

        guard let player else { return }
        var matched: Track?
        if let wanted = seen.song, wanted != state.song {
            matched = findTrack(wanted)
        }
        let phone = PhoneNow(playing: player.isPlaying, elapsed: player.elapsed(), starting: player.isStartingSong, nowMs: Self.nowMs())
        let result = Self.decide(seen: seen, state: state, matched: matched, phone: phone, offsetMs: offset,
                                 speed: hostSpeed.speed)
        state = result.state
        missing = state.missing
        // The host's speed only while we play the host's song (not when it is missing or nothing plays there).
        // Set before the actions, so a new song starts at it.
        player.follow(speed: state.track == nil ? nil : hostSpeed.speed)
        for action in result.actions {
            switch action {
            case .play(let track):
                startedKey = track.key
                player.play(tracks: [track], from: 0, shuffle: false)
            case .resume: player.play()
            case .pause: player.pause()
            case .seek(let seconds): player.seek(to: seconds)
            case .say(let text): message = text
            }
        }
    }

    // Looks the host's song up in this phone's library (the index is rebuilt only when the library size changed).
    private func findTrack(_ song: PartySong) -> Track? {
        let all = tracks()
        if index == nil || indexCount != all.count {
            index = ImportMatch.Index(tracks: all)
            indexCount = all.count
        }
        let wanted = WantedSong(title: song.title, artist: song.artist, album: song.album,
                                seconds: song.durationMs.map { Double($0) / 1000 })
        guard let index else { return nil }
        let answers: [Track?] = index.match([wanted])
        return answers.first ?? nil
    }

    // Both played the same song at the last answer, the host still does, and this phone stopped: the listener
    // paused (or took the headphones out). Not so when our copy of the song just ran out before the host's.
    nonisolated private static func pausedByListener(seen: TogetherSeen, state: ListenState, phone: PhoneNow) -> Bool {
        guard state.playedWithHost, !phone.playing, seen.playing, seen.song == state.song else { return false }
        guard let length = state.track?.durationMs else { return true }
        return max(phone.elapsed, state.lastElapsed) < Double(length) / 1000 - 5
    }

    // The listener's decision for one answer, as a pure function (tested without a player).
    // `matched` is the library match for seen.song; the caller only looks it up when the song differs from state.song.
    nonisolated static func decide(seen: TogetherSeen, state: ListenState, matched: Track?, phone: PhoneNow,
                       offsetMs: Int64, speed: Double = 1) -> (actions: [ListenAction], state: ListenState) {
        var state = state
        var actions: [ListenAction] = []
        if state.held {
            guard phone.playing else { return ([], state) }
            // Play pressed: catch up with the host, whatever plays there by now.
            state.held = false
            state.playedWithHost = false
            state.firstSeekPending = true
            actions.append(.say(nil))
        } else if pausedByListener(seen: seen, state: state, phone: phone) {
            state.held = true
            return ([.say("Paused. Press play to catch up with \(seen.hostName)")], state)
        }
        var next = state
        next.playedWithHost = seen.playing && phone.playing
        next.lastElapsed = phone.elapsed
        guard let wanted = seen.song else {
            next = ListenState()
            if phone.playing { actions.append(.pause) }
            actions.append(.say("\(seen.hostName) is not playing anything"))
            return (actions, next)
        }
        if wanted != state.song {
            next.song = wanted
            next.lastSeekMs = nil
            next.playedWithHost = false
            if let matched {
                next.track = matched
                next.missing = false
                next.firstSeekPending = true
                actions.append(.say(nil))
                actions.append(.play(matched))
            } else {
                next.track = nil
                next.missing = true
                next.firstSeekPending = false
                if phone.playing { actions.append(.pause) }
                actions.append(.say("Not in your library: \(wanted.title)"))
            }
            return (actions, next)
        }
        if state.missing { return ([], next) }

        // Same song, found: copy play/pause (a song that is just starting is left to start).
        if seen.playing != phone.playing {
            if !seen.playing { actions.append(.pause) } else if !phone.starting { actions.append(.resume) }
        }
        if phone.starting { return (actions, next) }

        let host = ListenAlongMath.hostPosition(positionMs: seen.positionMs, atMs: seen.atMs, playing: seen.playing,
                                                offsetMs: offsetMs, nowMs: phone.nowMs, speed: speed)
        var target = host + ListenAlongMath.seekLead
        if let length = state.track?.durationMs { target = min(target, Double(length) / 1000 - 1) }   // never past the end
        target = max(0, target)
        let sinceSeek = state.lastSeekMs.map { Double(phone.nowMs - $0) / 1000 } ?? .infinity
        if state.firstSeekPending {
            if abs(phone.elapsed - host) > ListenAlongMath.tolerance { actions.append(.seek(target)) }
            next.firstSeekPending = false
            next.lastSeekMs = phone.nowMs
        } else if ListenAlongMath.needsSeek(mine: phone.elapsed, host: host, secondsSinceLastSeek: sinceSeek) {
            actions.append(.seek(target))
            next.lastSeekMs = phone.nowMs
        }
        return (actions, next)
    }

    // MARK: reactions

    // Queues the others' fresh reactions from this answer (each id only once, at most 20 waiting).
    private func takeReactions(_ seen: TogetherSeen) {
        if let top = seen.messages.map(\.id).max() { lastLineId = max(lastLineId, top) }
        let fresh = ListenAlongMath.freshReactions(lines: seen.messages, me: myName() ?? "", nowServerMs: seen.serverMs)
        for item in fresh where !shownIDs.contains(item.id) {
            shownIDs.insert(item.id)
            let from = seen.messages.first(where: { $0.id == item.id })?.from ?? ""
            incoming.append(IncomingReaction(id: item.id, reaction: item.reaction, from: from))
        }
        if shownIDs.count > 200 { shownIDs = Set(shownIDs.filter { $0 > lastLineId - 50 }) }
        if incoming.count > 20 { incoming.removeFirst(incoming.count - 20) }
    }

    // The overlay finished with this one.
    func consume(id: Int) {
        incoming.removeAll { $0.id == id }
    }

    // The user's own tap: shows at once, and goes to the server (a "too fast" answer is dropped quietly).
    func react(_ reaction: Reaction) {
        guard role != .none, let code else { return }
        localReactionID -= 1
        incoming.append(IncomingReaction(id: localReactionID, reaction: reaction, from: myName() ?? "", mine: true))
        if incoming.count > 20 { incoming.removeFirst(incoming.count - 20) }
        let service = self.service
        Task { try? await service.togetherReact(code: code, reaction: reaction) }
    }

    // MARK: loop

    func appActiveChanged(_ active: Bool) {
        appActive = active
        // Only the host's looking depends on the app being in front; the listener keeps going (audio plays).
        if role == .host { startLoop() }
    }

    // One loop at a time. Listener: every `listenEvery`, also in the background. Host: every `hostEvery`, only while the app is active.
    private func startLoop() {
        loop?.cancel()
        loop = nil
        guard role != .none else { return }
        if role == .host && !appActive { return }
        let listening = role == .listener
        loop = Task { [weak self] in
            // The listener just applied its first answer in join(), so it waits first.
            var waitFirst = listening
            while !Task.isCancelled {
                guard let self else { return }
                if !waitFirst {
                    if listening { await self.listenTick() } else { await self.hostTick() }
                }
                waitFirst = false
                let seconds = listening ? self.listenEvery : self.hostEvery
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }
}
