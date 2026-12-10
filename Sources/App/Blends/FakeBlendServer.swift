import Foundation

// Batch 9c (B3): -FakeFriends: blends in memory whose mixes use songs from the library (so Play works).
// Starts with one joined blend with ana and one invite from bo.
actor FakeBlendServer: BlendService {
    private let library: [Track]
    private var list: [BlendSummary]
    private var serial = 0

    init(library: [Track]) {
        self.library = library
        list = [
            BlendSummary(id: "b-ana",
                         members: [BlendMember(username: "me", joined: true), BlendMember(username: "ana", joined: true)],
                         joined: true, invitedBy: nil, createdAt: "2026-12-01T10:00:00Z"),
            BlendSummary(id: "b-bo",
                         members: [BlendMember(username: "bo", joined: true), BlendMember(username: "me", joined: false)],
                         joined: false, invitedBy: "bo", createdAt: "2026-12-08T10:00:00Z"),
        ]
    }

    func blends() async throws -> [BlendSummary] { list }

    func createBlend(usernames: [String]) async throws -> BlendSummary {
        guard (1...9).contains(usernames.count) else { throw GufyError.server(422) }
        serial += 1
        let made = BlendSummary(
            id: "b-new-\(serial)",
            members: [BlendMember(username: "me", joined: true)] + usernames.map { BlendMember(username: $0, joined: false) },
            joined: true, invitedBy: nil, createdAt: "2026-12-10T10:00:00Z")
        list.append(made)
        return made
    }

    func joinBlend(id: String) async throws {
        guard let at = list.firstIndex(where: { $0.id == id }) else { throw GufyError.server(404) }
        list[at].joined = true
        for i in list[at].members.indices where list[at].members[i].username == "me" { list[at].members[i].joined = true }
    }

    func leaveBlend(id: String) async throws {
        guard list.contains(where: { $0.id == id }) else { throw GufyError.server(404) }
        list.removeAll { $0.id == id }
    }

    func blendMix(id: String) async throws -> BlendMix {
        guard let blend = list.first(where: { $0.id == id }) else { throw GufyError.server(404) }
        let songs = mixSongs()
        let two = BlendMix.joinedCount(blend.members) >= 2
        return BlendMix(
            id: id, day: "2026-12-10", members: blend.members,
            tasteMatch: two ? 72 : nil,
            togetherSong: two ? songs.first : nil,
            togetherArtist: two ? songs.first?.artist : nil,
            songs: songs)
    }

    // Up to 20 songs from the library (or made-up ones), taken in turns from me and ana.
    private func mixSongs() -> [BlendMixSong] {
        let picked: [BlendMixSong] = library.prefix(20).enumerated().map { n, track in
            BlendMixSong(title: track.title, artist: track.artist, album: track.album, from: n % 2 == 0 ? ["me"] : ["ana"])
        }
        if !picked.isEmpty { return picked }
        return (1...12).map { n in
            BlendMixSong(title: "Made-up song \(n)", artist: "Made-up artist", album: "Made-up album", from: n % 2 == 0 ? ["me"] : ["ana"])
        }
    }
}

extension BlendMix {
    /// How many members have joined.
    static func joinedCount(_ members: [BlendMember]) -> Int { members.filter(\.joined).count }
}
