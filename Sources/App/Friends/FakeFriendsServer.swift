import Foundation

// Batch 9c (B1): -FakeFriends: a made-up friend list in memory (no network), for UI tests and screenshots.
actor FakeFriendsServer: FriendsService {
    func following() async throws -> [FriendName] { [] } // TODO(B1)
    func follow(username: String) async throws {} // TODO(B1)
    func unfollow(username: String) async throws {} // TODO(B1)
    func friendsActivity() async throws -> [FriendActivity] { [] } // TODO(B1)
    func sendPresence(_ playing: FriendPlaying?) async throws -> Bool { true } // TODO(B1)
    func setShareActivity(_ on: Bool) async throws {} // TODO(B1)
}
