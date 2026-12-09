import Foundation
import CoreGraphics

// Batch 8 (B3): when a sideways drag on the Now Playing cover counts as "skip".
enum CoverSwipe: Equatable {
    case next, previous, none
}

enum CoverSwipeRules {
    static let minimumDistance: CGFloat = 70      // a drag this far sideways skips
    static let minimumPredicted: CGFloat = 120    // or a quick flick that would end this far
    static let maxFollow: CGFloat = 40            // how far the cover may follow the finger

    // dx, dy: how far the finger moved. predictedDx: where the drag would end (iOS's own guess).
    // Left (negative dx) = next song, right = previous. Never while pinching or while the hold menu is open.
    static func decide(dx: CGFloat, dy: CGFloat, predictedDx: CGFloat, pinching: Bool, menuOpen: Bool) -> CoverSwipe {
        if pinching || menuOpen { return .none }
        let far = abs(dx) >= minimumDistance || abs(predictedDx) >= minimumPredicted
        let sideways = abs(dx) >= 2 * abs(dy)
        guard far && sideways && dx != 0 else { return .none }
        return dx < 0 ? .next : .previous
    }

    // How far the cover moves while the finger drags: soft, never more than maxFollow.
    static func follow(dx: CGFloat) -> CGFloat {
        let moved = maxFollow * CGFloat(tanh(Double(abs(dx)) / 120.0))
        return dx < 0 ? -moved : moved
    }
}
