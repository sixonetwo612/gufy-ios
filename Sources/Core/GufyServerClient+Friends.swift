import Foundation

// Batch 9c (B1): follows, now playing and the sharing switch on the Gufy server. See FriendsService for each call.
extension GufyServerClient: FriendsService {
    func following() async throws -> [FriendName] { [] } // TODO(B1)
    func follow(username: String) async throws {} // TODO(B1)
    func unfollow(username: String) async throws {} // TODO(B1)
    func friendsActivity() async throws -> [FriendActivity] { [] } // TODO(B1)
    func sendPresence(_ playing: FriendPlaying?) async throws -> Bool { false } // TODO(B1)
    func setShareActivity(_ on: Bool) async throws {} // TODO(B1)
}
