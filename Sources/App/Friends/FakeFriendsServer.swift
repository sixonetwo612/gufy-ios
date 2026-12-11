import Foundation

// Batch 9c (B1): -FakeFriends: a made-up friend list in memory (no network), for UI tests and screenshots.
actor FakeFriendsServer: FriendsService {
    private var names = ["ana", "bo", "cy"]
    private let songs: [String: FriendPlaying] = [
        "ana": FriendPlaying(title: "Midnight Drive", artist: "Neon Coast", album: "After Hours", startedAt: nil, duration: 215),
        "bo": FriendPlaying(title: "Paper Boats", artist: "The Low Tide", album: nil, startedAt: nil, duration: 187)
    ]

    func following() async throws -> [FriendName] { names.map { FriendName(username: $0) } }

    func follow(username: String) async throws {
        let lower = username.lowercased()
        if lower == "nobody" { throw GufyError.server(404) }
        if lower == "me" { throw GufyError.server(422) }
        if !names.contains(where: { $0.lowercased() == lower }) { names.append(username) }
    }

    func unfollow(username: String) async throws {
        names.removeAll { $0.lowercased() == username.lowercased() }
    }

    func friendsActivity() async throws -> [FriendActivity] {
        names.compactMap { name in
            songs[name.lowercased()].map { FriendActivity(user: name, playing: $0, at: Int64(Date().timeIntervalSince1970)) }
        }
    }

    func sendPresence(_ playing: FriendPlaying?) async throws -> Bool { true }
    func setShareActivity(_ on: Bool) async throws {}
}
