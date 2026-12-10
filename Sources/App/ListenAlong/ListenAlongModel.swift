import Foundation

// Batch 9c (B2): Listen along. See DESIGN.md "Friends (phase 12 batch 9c)" and ListenAlongMath for the sums.
// Host: startSharing() makes a together session (or reuses the party's when PartyModel is hosting; the party then keeps
//   sending updates) and sends the song, position and play state on every change and every 10 s while playing.
// Listener: join(code:) polls GET ?since= every 2 s while listening (also in the background, as audio plays), plays the
//   host's song from its own library (ImportMatch), copies play/pause, seeks when ListenAlongMath.needsSeek says so.
//   Song not in the library: "Not in your library", paused until the host's next song.
// Both: react(_:) sends a reaction; others' fresh reactions are queued for ReactionOverlay, delayed to the beat.
@MainActor
final class ListenAlongModel: ObservableObject {
    enum Role: Equatable { case none, host, listener }

    @Published private(set) var role: Role = .none
    @Published private(set) var code: String?
    @Published private(set) var message: String?

    let isFake: Bool
    private let service: ListenAlongService
    private weak var player: PlayerModel?
    private weak var party: PartyModel?
    private let tracks: () -> [Track]
    private let isSignedIn: () -> Bool
    private let myName: () -> String?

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

    func startSharing() async {} // TODO(B2)
    func stopSharing() async {} // TODO(B2)
    func join(code: String) async -> Bool { false } // TODO(B2)
    func leave() {} // TODO(B2)
    func react(_ reaction: Reaction) {} // TODO(B2)
    func appActiveChanged(_ active: Bool) {} // TODO(B2)
}
