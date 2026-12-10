import Foundation

// Batch 9c (B3): blends with friends. The list (joined + invites), the week's mix per blend (WeeklyBlendStore),
// and play: match the mix to the library (ImportMatch), skip missing songs, order with MixOrder.smoothOrder, play.
@MainActor
final class BlendsModel: ObservableObject {
    @Published private(set) var blends: [BlendSummary] = []
    @Published private(set) var message: String?
    @Published private(set) var busy = false

    let isFake: Bool
    private let service: BlendService
    private weak var player: PlayerModel?
    private let tracks: () -> [Track]
    private let isSignedIn: () -> Bool

    init(service: BlendService, player: PlayerModel, isFake: Bool = false,
         tracks: @escaping () -> [Track], isSignedIn: @escaping () -> Bool) {
        self.service = service
        self.player = player
        self.isFake = isFake
        self.tracks = tracks
        self.isSignedIn = isSignedIn
    }

    var canUse: Bool { isFake || isSignedIn() }

    func refresh() async {} // TODO(B3)
    func weeklyMix(id: String) async -> BlendMix? { nil } // TODO(B3)
    func create(with usernames: [String]) async -> BlendSummary? { nil } // TODO(B3)
    func join(id: String) async {} // TODO(B3)
    func leave(id: String) async {} // TODO(B3)
    func play(_ mix: BlendMix) async {} // TODO(B3)
}
