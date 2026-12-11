import Foundation

// Batch 9c (B2): -FakeFriends: a together session in memory with a made-up host ("ana") playing the first song of the
// library, and ana reacts every 6 seconds (the six reactions in turn). The caller is "me". No network.
actor FakeListenAlongServer: ListenAlongService {
    static let code = "ABC234"
    static let reactEveryMs: Int64 = 6000

    private let library: [Track]
    private let startedMs: Int64          // when this fake began: the host's song is 20 s in at this moment
    private var lines: [TogetherLine] = []
    private var anaMade = 0                // how many of ana's reactions are in `lines`
    private var started = false            // "me" started a session of its own

    init(library: [Track]) {
        self.library = library
        startedMs = Self.nowMs()
    }

    private static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    func togetherStart() async throws -> TogetherSession {
        started = true
        return TogetherSession(code: Self.code, hostName: "me")
    }

    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {}
    func togetherEnd(code: String) async throws { started = false }

    // Adds ana's reactions that are due by now (one per 6 s since the start).
    private func makeDueLines(now: Int64) {
        let reactions = Reaction.allCases
        while startedMs + Int64(anaMade + 1) * Self.reactEveryMs <= now {
            let at = startedMs + Int64(anaMade + 1) * Self.reactEveryMs
            lines.append(TogetherLine(id: lines.count + 1, from: "ana", kind: "react",
                                      text: reactions[anaMade % reactions.count].rawValue, song: nil, atMs: at))
            anaMade += 1
        }
    }

    func togetherLook(code: String, since: Int) async throws -> TogetherSeen? {
        guard PartyLink.code(code) != nil else { return nil }
        let now = Self.nowMs()
        makeDueLines(now: now)
        let song = library.first.map {
            PartySong(title: $0.title, artist: $0.artist, album: $0.album, durationMs: $0.durationMs)
        }
        return TogetherSeen(code: Self.code, hostName: "ana", song: song, positionMs: 20_000, playing: true,
                            atMs: startedMs, version: 1, serverMs: now, members: ["ana", "me"], hosting: started,
                            messages: lines.filter { $0.id > since })
    }

    func togetherReact(code: String, reaction: Reaction) async throws {
        let now = Self.nowMs()
        makeDueLines(now: now)
        lines.append(TogetherLine(id: lines.count + 1, from: "me", kind: "react", text: reaction.rawValue, song: nil, atMs: now))
    }

    // The other party calls are not used by Listen along.
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView { throw GufyError.server(501) }
    func partyView(code: String) async throws -> PartyView? { nil }
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] { [] }
    func partyAdd(code: String, key: String) async throws -> PartyItem { throw GufyError.server(501) }
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem { throw GufyError.server(501) }
    func partyRemove(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyPlayed(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyKick(code: String, name: String) async throws -> PartyView { throw GufyError.server(501) }
}
