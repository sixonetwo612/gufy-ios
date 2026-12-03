import Foundation

// What a sideways swipe on the mini player should do.
enum MiniSwipeAction: Equatable {
    case next        // swipe left
    case previous    // swipe right
    case none
}

// The rule for a swipe on the mini player. Kept apart from the view so it can be tested.
enum MiniSwipe {
    /// dx and dy are how far the finger moved; predictedDx is where the finger was heading.
    static func action(dx: Double, dy: Double, predictedDx: Double) -> MiniSwipeAction {
        // It has to be a mostly sideways drag.
        guard abs(dx) > 1.5 * abs(dy) else { return .none }
        // Far enough on its own, or a short but fast flick in the same direction.
        let farEnough = abs(dx) >= 50
        let fastFlick = abs(dx) >= 20 && abs(predictedDx) >= 120 && (predictedDx < 0) == (dx < 0)
        guard farEnough || fastFlick else { return .none }
        return dx < 0 ? .next : .previous
    }

    /// How far the content follows the finger: damped, and never more than 40 points.
    static func follow(_ dx: Double) -> Double {
        max(-40, min(40, dx * 0.4))
    }
}
