import SwiftUI

// Batch 9d: the saved song moments (moments.json in Application Support/Gufy, MomentList rules).
// One shared copy, so Now Playing's "Save moment" row needs no new environment object. Builder B3.
@MainActor
final class MomentsModel: ObservableObject {
    static let shared = MomentsModel()

    @Published private(set) var list = MomentList()

    // Saves the 15 s around what is playing now (MomentMath.window), gives a light haptic and
    // a VoiceOver announcement "Moment saved". Does nothing without a playing song.
    func saveNow(player: PlayerModel) {
        // TODO(B3)
    }
}
