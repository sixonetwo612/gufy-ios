import Foundation
import SwiftUI

// Batch 5b: the party queue, on the phone. One model, made once and given to the screens.
//
// As HOST: starting a party sends the library list, turns the party on, and then (every few seconds, while the party is on) looks at
// the party, lets PartyPlan decide what changes in the queue, and carries it out (PlayerModel.applyParty / setUpcomingOrder). The
// party songs sit first in "next up", in vote order. A song that starts playing is reported played. The host also tells the server what
// plays now. The party code and `placed` (party id -> queue place) live in memory only: after a relaunch the party shows as ended.
//
// As GUEST (with the app): joins by code, looks every few seconds ONLY while the guest screen is open and the app is in front, votes,
// adds songs of the host's library and takes back its own. The guest's phone plays nothing.
//
// Rules: never more than one look in flight; no timers and no polling when no party is on and no guest screen is open; logs never hold
// an address, token, name, song or code; JSON is decoded by the client, off the main thread.
@MainActor
final class PartyModel: ObservableObject {
    enum Role: Equatable { case none, host, guest }

    @Published private(set) var role: Role = .none
    @Published private(set) var code: String?
    @Published private(set) var view: PartyView?
    @Published private(set) var message: String?
    @Published private(set) var busy = false
    @Published private(set) var results: [LibrarySongWire] = []

    // True in a -FakeParty run: the Party card shows even when not signed in, and nothing touches the network.
    let isFake: Bool
    // Seconds between looks, and the longest wait between two "what plays now" messages (tests make them short).
    var lookInterval: TimeInterval
    var updateEvery: TimeInterval
    var searchDelay: TimeInterval = 0.3

    private let service: PartyService
    private let player: PlayerModel
    private let allTracks: () -> [Track]
    private let isSignedIn: () -> Bool
    private let pageBase: () -> URL?
    private let upload: ([Track]) async -> Bool

    // Host state (memory only).
    private var placed: [Int: Int] = [:]          // party item id -> queue place id
    private var reported = Set<Int>()             // party item ids already sent as played
    private var library: [String: Track] = [:]    // the phone's songs by key
    private var lastSent: SentUpdate?
    private var loop: Task<Void, Never>?
    private var looking = false
    private var lookGeneration = 0               // bumped when a party ends, so an old look can't clear the new look's `looking`
    private var lookFailed = false               // the last look failed (its message goes when one works)
    private var guestLookFailed = false          // the same, for the guest's looks
    // Guest state.
    private var guestScreenOn = false
    private var appActive = true
    private var searchTask: Task<Void, Never>?

    private struct SentUpdate {
        let key: String?
        let playing: Bool
        let position: Double
        let at: Date
    }

    init(service: PartyService, player: PlayerModel, isFake: Bool = false,
         lookInterval: TimeInterval = 3, updateEvery: TimeInterval = 10,
         tracks: @escaping () -> [Track], isSignedIn: @escaping () -> Bool,
         pageBase: @escaping () -> URL?, upload: @escaping ([Track]) async -> Bool) {
        self.service = service
        self.player = player
        self.isFake = isFake
        self.lookInterval = lookInterval
        self.updateEvery = updateEvery
        allTracks = tracks
        self.isSignedIn = isSignedIn
        self.pageBase = pageBase
        self.upload = upload
    }

    var isHosting: Bool { role == .host }

    // The guests' web page for this party (the QR code and Share), from the Away address, else the Home address.
    var pageLink: URL? {
        guard let code, let base = pageBase() else { return nil }
        return PartyLink.page(base: base, code: code)
    }

    func clearMessage() { message = nil }

    // MARK: host

    func startParty() async {
        guard role == .none, !busy else { return }
        guard isSignedIn() else { message = "Sign in to your Gufy server first."; return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let session = try await service.togetherStart()
            let tracks = allTracks()
            let byKey = await Task.detached(priority: .userInitiated) {
                Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            }.value
            let sent = await upload(tracks)
            let first = try await service.partySettings(code: session.code, on: true, perGuest: nil)
            library = byKey
            placed = [:]
            reported = []
            lastSent = nil
            code = session.code
            view = first
            role = .host
            if !sent { message = "Your song list could not be sent yet, so guests may not find songs to add." }
            Log.shared.write("party started")
            await hostLook()
            startLoop()
        } catch {
            message = friendly(error)
        }
    }

    func endParty() async {
        guard role == .host, let code else { return }
        let ending = code
        stopLoop()
        searchTask?.cancel()
        clearHostState()
        Log.shared.write("party ended by host")
        do { try await service.togetherEnd(code: ending) } catch { /* the server's session times out by itself */ }
    }

    func remove(_ item: PartyItem) async {
        guard let code else { return }
        do { view = try await service.partyRemove(code: code, id: item.id) } catch { message = friendly(error) }
    }

    func kick(_ name: String) async {
        guard role == .host, let code else { return }
        do { view = try await service.partyKick(code: code, name: name) } catch { message = friendly(error) }
    }

    func setPerGuest(_ number: Int) async {
        guard role == .host, let code else { return }
        do { view = try await service.partySettings(code: code, on: true, perGuest: min(10, max(1, number))) } catch { message = friendly(error) }
    }

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let seconds = self?.lookInterval else { return }
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if Task.isCancelled { return }
                guard let self else { return }
                await self.hostLook()
            }
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
    }

    private func clearHostState() {
        role = .none
        code = nil
        view = nil
        placed = [:]
        reported = []
        library = [:]
        lastSent = nil
        results = []
        looking = false
        lookGeneration += 1
    }

    // True while this phone still hosts this very party (a late answer from an older party fails this).
    private func stillHosting(_ code: String) -> Bool { role == .host && self.code == code }

    // The session is gone (the server says 404): stop and show it as ended.
    private func sessionEnded(_ text: String) {
        stopLoop()
        searchTask?.cancel()
        clearHostState()
        message = text
    }

    // One look as host: read the party, change the queue, report what plays, tell what plays. Internal so tests can drive it.
    func hostLook() async {
        guard role == .host, let code, !looking else { return }
        guard isSignedIn() else { sessionEnded("You were signed out, so the party stopped."); return }
        looking = true
        let generation = lookGeneration
        defer { if lookGeneration == generation { looking = false } }
        do {
            let answer = try await service.partyView(code: code)
            guard stillHosting(code) else { return }
            guard let seen = answer else { sessionEnded("The party ended."); return }
            view = seen
            if lookFailed { message = nil; lookFailed = false }
            applyLook(seen)
            await reportStarted(code: code)
            await closeGoneSongs(code: code)
            await sendUpdate(code: code)
        } catch let error as GufyError where error == .server(404) {
            guard stillHosting(code) else { return }
            sessionEnded("The party ended.")
        } catch {
            guard stillHosting(code) else { return }
            message = friendly(error)
            lookFailed = true
        }
    }

    // Puts the look's open songs in the queue (PartyPlan decides, PlayerModel carries it out).
    private func applyLook(_ seen: PartyView) {
        let songs = library
        let changes = PartyPlan.changes(open: seen.items, placed: placed, playingPlace: player.queue.current?.id,
                                        has: { songs[$0] != nil })
        if !changes.isEmpty {
            let added = player.applyParty(changes, tracks: { songs[$0] }, placed: placed)
            for gone in changes.drop { placed[gone] = nil }
            placed.merge(added) { _, new in new }
        }
        let upcoming = player.queue.upcoming.map { $0.id }
        let places = seen.items.compactMap { placed[$0.id] }
        if let order = PartyPlan.upcomingOrder(upcoming: upcoming, partyPlaces: places) {
            player.setUpcomingOrder(order)
        }
    }

    // Tells the server (once each) about every placed party song that has started, even one skipped before a look saw it playing.
    private func reportStarted(code: String) async {
        let ids = PartyPlan.started(playingPlace: player.queue.current?.id,
                                    historyPlaces: Set(player.queue.history.map { $0.id }), placed: placed)
        for id in ids where !reported.contains(id) {
            guard stillHosting(code) else { return }
            reported.insert(id)
            do {
                let seen = try await service.partyPlayed(code: code, id: id)
                guard stillHosting(code) else { return }
                placed[id] = nil
                view = seen
            } catch let error as GufyError where error == .server(404) {
                // Not open any more (taken back): nothing to report.
                guard stillHosting(code) else { return }
                placed[id] = nil
            } catch {
                guard stillHosting(code) else { return }
                reported.remove(id)        // try again at the next look
                message = friendly(error)
            }
        }
    }

    // A party song the host took out of the queue (swipe, remove, clear) is closed on the server with its remove call.
    private func closeGoneSongs(code: String) async {
        let ids = PartyPlan.goneFromQueue(queuePlaces: Set(player.queue.items.map { $0.id }), placed: placed)
        for id in ids {
            guard stillHosting(code) else { return }
            do {
                let seen = try await service.partyRemove(code: code, id: id)
                guard stillHosting(code) else { return }
                placed[id] = nil
                view = seen
            } catch let error as GufyError where error == .server(404) {
                guard stillHosting(code) else { return }
                placed[id] = nil           // already closed on the server
            } catch {
                guard stillHosting(code) else { return }
                message = friendly(error)  // placed stays: tried again at the next look
            }
        }
    }

    // Tells the server what plays: when the song, play/pause or the spot (a seek) changed, else at most every `updateEvery` seconds.
    private func sendUpdate(code: String) async {
        let track = player.currentTrack
        let playing = player.isPlaying
        let position = player.elapsed()
        let now = Date()
        var due = lastSent == nil
        if let last = lastSent {
            let moved = last.playing ? now.timeIntervalSince(last.at) * PlaybackSpeed.chosen() : 0
            if last.key != track?.key || last.playing != playing || abs(position - (last.position + moved)) > 3 {
                due = true
            } else if now.timeIntervalSince(last.at) >= updateEvery {
                due = true
            }
        }
        guard due else { return }
        let song = track.map { PartySong(title: $0.title, artist: $0.artist, album: $0.album, durationMs: $0.durationMs) }
        do {
            try await service.togetherUpdate(code: code, song: song, positionMs: Int(position * 1000), playing: playing)
            guard stillHosting(code) else { return }
            lastSent = SentUpdate(key: track?.key, playing: playing, position: position, at: now)
        } catch let error as GufyError where error == .server(404) {
            guard stillHosting(code) else { return }
            sessionEnded("The party ended.")
        } catch {
            guard stillHosting(code) else { return }
            message = friendly(error)
        }
    }

    // MARK: guest

    // Joins a party by a typed code. True when the guest screen can show.
    func join(typed: String) async -> Bool {
        guard role != .host else { message = "You are hosting a party right now."; return false }
        guard isSignedIn() else { message = "Sign in to your Gufy server first."; return false }
        guard let wanted = PartyLink.code(typed) else { message = "That is not a party code."; return false }
        guard !busy else { return false }
        busy = true
        message = nil
        defer { busy = false }
        do {
            guard let seen = try await service.partyView(code: wanted) else {
                message = "There is no party with that code."
                return false
            }
            leave()
            code = wanted
            view = seen
            role = .guest
            updateGuestLoop()
            return true
        } catch {
            message = friendly(error)
            return false
        }
    }

    func leave() {
        guard role == .guest else { return }
        stopLoop()
        searchTask?.cancel()
        role = .none
        code = nil
        view = nil
        results = []
        looking = false
        lookGeneration += 1
    }

    // The guest screen came on or went off the screen.
    func guestScreenChanged(visible: Bool) {
        guestScreenOn = visible
        updateGuestLoop()
    }

    // The app came to the front or went away (scene phase).
    func appActiveChanged(_ active: Bool) {
        appActive = active
        updateGuestLoop()
    }

    private func updateGuestLoop() {
        guard role == .guest, guestScreenOn, appActive else {
            if role != .host { stopLoop() }
            return
        }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.guestLook()
                let seconds = self.lookInterval
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    func guestLook() async {
        guard role == .guest, let code, !looking else { return }
        looking = true
        let generation = lookGeneration
        defer { if lookGeneration == generation { looking = false } }
        do {
            let answer = try await service.partyView(code: code)
            guard role == .guest, self.code == code else { return }
            guard let seen = answer else { guestPartyEnded(); return }
            view = seen
            if guestLookFailed { message = nil; guestLookFailed = false }
        } catch let error as GufyError where error == .server(404) {
            guard role == .guest, self.code == code else { return }
            guestPartyEnded()
        } catch let error as GufyError where error == .server(403) {
            // The host removed this guest: same as the party ending for them (this also stops the polling).
            guard role == .guest, self.code == code else { return }
            leave()
            message = "You were removed from this party."
        } catch {
            guard role == .guest, self.code == code else { return }
            message = friendly(error)
            guestLookFailed = true
        }
    }

    private func guestPartyEnded() {
        leave()
        message = "That party has ended."
    }

    // One vote button: votes for the song, or takes the vote back.
    func toggleVote(_ item: PartyItem) async {
        guard let code else { return }
        do {
            let changed = try await service.partyVote(code: code, id: item.id, up: !item.voted)
            replace(changed)
        } catch {
            message = friendly(error)
        }
    }

    func add(_ song: LibrarySongWire) async {
        guard let code else { return }
        do {
            _ = try await service.partyAdd(code: code, key: song.key)
            message = nil
            if let seen = try await service.partyView(code: code), self.code == code { view = seen }
        } catch {
            message = friendly(error)
        }
    }

    // The search box: waits `searchDelay` after the last key, then asks for songs of the HOST's library.
    func search(_ text: String) {
        searchTask?.cancel()
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code, !wanted.isEmpty else { results = []; return }
        searchTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.searchDelay * 1_000_000_000))
            if Task.isCancelled { return }
            do {
                let found = try await self.service.partySearch(code: code, query: wanted)
                if !Task.isCancelled, self.code == code { self.results = found }
            } catch {
                if !Task.isCancelled { self.message = self.friendly(error) }
            }
        }
    }

    // MARK: helpers

    // Puts a changed song into the list again (a vote moves it), keeping the server's order rule.
    private func replace(_ item: PartyItem) {
        guard let seen = view, seen.items.contains(where: { $0.id == item.id }) else { return }
        var items = seen.items.map { $0.id == item.id ? item : $0 }
        items.sort { a, b in
            if a.votes != b.votes { return a.votes > b.votes }
            if a.atMs != b.atMs { return a.atMs < b.atMs }
            return a.id < b.id
        }
        view = PartyView(code: seen.code, hostName: seen.hostName, on: seen.on, perGuest: seen.perGuest, song: seen.song,
                         positionMs: seen.positionMs, playing: seen.playing, atMs: seen.atMs, serverMs: seen.serverMs,
                         items: items, guests: seen.guests, me: seen.me)
    }

    // A one-line message for the screen.
    private func friendly(_ error: Error) -> String {
        if let known = error as? GufyError {
            switch known {
            case .server(409):
                // The host (or anyone with no personal limit) can only hit a full queue.
                if role == .host || view?.me.left == nil { return "The party queue is full." }
                let most = view?.perGuest ?? 1
                return "You can add \(most) song\(most == 1 ? "" : "s") at a time"
            case .server(404): return "That party is gone."
            case .server(403): return "You can't do that in this party."
            default: return known.message
            }
        }
        return "Something went wrong. Try again."
    }
}
