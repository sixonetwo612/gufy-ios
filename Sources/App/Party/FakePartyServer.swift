import Foundation

// A party server that lives in memory, for -FakeParty and the tests. It holds one party, ABC234, hosted by "vin", with 3 guests
// (mia, leo, sam) and 4 queued songs taken from the first songs of the library it is given. No network.
// The caller is "vin" once `togetherStart` was called (the host), else "you" (a guest).
actor FakePartyServer: PartyService {
    static let code = "ABC234"
    static let hostName = "vin"
    static let guestName = "you"

    private struct Row {
        let id: Int
        let track: Track
        let by: String
        let atMs: Int64
        var voters: Set<String>
    }

    private let library: [Track]
    private var rows: [Row] = []
    private var guests = ["mia", "leo", "sam"]
    private var perGuest = 3
    private var nextID = 5
    private var hosting = false
    private var ended = false
    private var song: PartySong?
    private var currentCode = FakePartyServer.code   // changes when a test asks for a new code at the next start
    private var nextCode: String?
    private var kicked = false                        // the guest was removed: looks answer 403
    private var queueFull = false                     // adding answers 409 to everyone
    private var stallSeconds: Double?                 // the next look waits this long, then answers "no such party"

    // Counters the tests read.
    private(set) var lookCount = 0
    private(set) var settingsCalls = 0
    private(set) var playedIDs: [Int] = []
    private(set) var removedIDs: [Int] = []
    private(set) var updateCount = 0
    private(set) var endCount = 0

    // The 4 songs get 3, 2, 2 and 1 votes, so the party order is ids 1, 2, 3, 4.
    init(library: [Track]) {
        self.library = library
        let by = ["mia", "leo", "sam", "vin"]
        let voters: [Set<String>] = [["mia", "leo", "sam"], ["leo", "sam"], ["mia", "sam"], ["vin"]]
        for (n, track) in library.prefix(4).enumerated() {
            rows.append(Row(id: n + 1, track: track, by: by[n], atMs: Int64((n + 1) * 1000), voters: voters[n]))
        }
    }

    // MARK: test hooks

    // Someone else voted: these names now vote for the song.
    func addVotes(id: Int, by names: [String]) {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[at].voters.formUnion(names)
    }

    // The song leaves the queue (taken back or removed).
    func dropRow(id: Int) {
        rows.removeAll { $0.id == id }
    }

    // The guest ("you") is removed from the party: its looks answer 403 from now on.
    func kickGuestSelf() { kicked = true }

    // The queue is full: every add answers 409.
    func fillQueue() { queueFull = true }

    // The next start gets this new code (so an old, late answer can be told from the new party).
    func useCodeOnNextStart(_ newCode: String) { nextCode = newCode }

    // The next look waits this long and then answers "gone" (a late answer from an ended party).
    func stallNextView(seconds: Double) { stallSeconds = seconds }

    // MARK: PartyService

    private var me: String { hosting ? Self.hostName : Self.guestName }

    private func item(_ row: Row, for name: String) -> PartyItem {
        PartyItem(id: row.id, key: row.track.key, title: row.track.title, artist: row.track.artist, album: row.track.album,
                  durationMs: row.track.durationMs, by: row.by, atMs: row.atMs, votes: row.voters.count,
                  voted: row.voters.contains(name), mine: row.by == name)
    }

    private func makeView() -> PartyView {
        let name = me
        let sorted = rows.sorted {
            if $0.voters.count != $1.voters.count { return $0.voters.count > $1.voters.count }
            if $0.atMs != $1.atMs { return $0.atMs < $1.atMs }
            return $0.id < $1.id
        }
        let open = rows.filter { $0.by == name }.count
        return PartyView(code: currentCode, hostName: Self.hostName, on: true, perGuest: perGuest, song: song, positionMs: 0,
                         playing: song != nil, atMs: 0, serverMs: 0, items: sorted.map { item($0, for: name) }, guests: guests,
                         me: PartyMe(name: name, guest: false, host: hosting, open: open, left: hosting ? nil : max(0, perGuest - open)))
    }

    func togetherStart() async throws -> TogetherSession {
        hosting = true
        ended = false
        if let nextCode { currentCode = nextCode; self.nextCode = nil }
        return TogetherSession(code: currentCode, hostName: Self.hostName)
    }

    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {
        guard code == currentCode, !ended else { throw GufyError.server(404) }
        updateCount += 1
        self.song = song
    }

    func togetherEnd(code: String) async throws {
        endCount += 1
        ended = true
        hosting = false
    }

    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView {
        guard code == currentCode, !ended else { throw GufyError.server(404) }
        settingsCalls += 1
        if let perGuest { self.perGuest = min(10, max(1, perGuest)) }
        return makeView()
    }

    func partyView(code: String) async throws -> PartyView? {
        if let wait = stallSeconds {
            stallSeconds = nil
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            return nil
        }
        if kicked, !hosting { throw GufyError.server(403) }
        guard code == currentCode, !ended else { return nil }
        lookCount += 1
        return makeView()
    }

    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] {
        guard code == currentCode, !ended else { throw GufyError.server(404) }
        let needle = query.lowercased()
        guard !needle.isEmpty else { return [] }
        return library.filter { $0.title.lowercased().contains(needle) || $0.artist.lowercased().contains(needle) }
            .prefix(30)
            .map { LibrarySongWire(key: $0.key, title: $0.title, artist: $0.artist, album: $0.album, durationMs: $0.durationMs) }
    }

    func partyAdd(code: String, key: String) async throws -> PartyItem {
        guard code == currentCode, !ended else { throw GufyError.server(404) }
        guard let track = library.first(where: { $0.key == key }) else { throw GufyError.server(404) }
        if queueFull { throw GufyError.server(409) }
        let name = me
        // A song already open only gets the caller's vote.
        if let at = rows.firstIndex(where: { $0.track.key == key }) {
            rows[at].voters.insert(name)
            return item(rows[at], for: name)
        }
        if !hosting, rows.filter({ $0.by == name }).count >= perGuest { throw GufyError.server(409) }
        let row = Row(id: nextID, track: track, by: name, atMs: Int64(nextID * 1000), voters: [name])
        nextID += 1
        rows.append(row)
        return item(row, for: name)
    }

    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem {
        guard code == currentCode, !ended, let at = rows.firstIndex(where: { $0.id == id }) else { throw GufyError.server(404) }
        if up { rows[at].voters.insert(me) } else { rows[at].voters.remove(me) }
        return item(rows[at], for: me)
    }

    func partyRemove(code: String, id: Int) async throws -> PartyView {
        guard code == currentCode, !ended, let at = rows.firstIndex(where: { $0.id == id }) else { throw GufyError.server(404) }
        guard hosting || rows[at].by == me else { throw GufyError.server(403) }
        rows.remove(at: at)
        removedIDs.append(id)
        return makeView()
    }

    func partyPlayed(code: String, id: Int) async throws -> PartyView {
        guard code == currentCode, !ended, let at = rows.firstIndex(where: { $0.id == id }) else { throw GufyError.server(404) }
        playedIDs.append(id)
        rows.remove(at: at)
        return makeView()
    }

    func partyKick(code: String, name: String) async throws -> PartyView {
        guard code == currentCode, !ended else { throw GufyError.server(404) }
        guests.removeAll { $0 == name }
        rows.removeAll { $0.by == name }
        return makeView()
    }
}
