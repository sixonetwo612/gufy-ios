import Foundation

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

    init(service: FriendsService, player: PlayerModel, isFake: Bool = false, isSignedIn: @escaping () -> Bool) {
        self.service = service
        self.player = player
        self.isFake = isFake
        self.isSignedIn = isSignedIn
    }

    var canUse: Bool { isFake || isSignedIn() }

    func refresh() async {} // TODO(B1)
    /// Follows `username` (trimmed). False + `message` on failure ("No one is called x", "That's you").
    func add(username: String) async -> Bool { false } // TODO(B1)
    func remove(username: String) async {} // TODO(B1)
    func shelfVisible(_ visible: Bool) {} // TODO(B1)
    func appActiveChanged(_ active: Bool) {} // TODO(B1)
}
