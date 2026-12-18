import Foundation

// The angle maths for the round song-shape bar (the Wheel look).
enum SkinRing {
    /// A point `dx`, `dy` from the centre of the ring (screen coordinates, y points down) as a
    /// fraction of the way round: 0 at 12 o'clock, 0.25 at 3 o'clock, 0.5 at 6, 0.75 at 9.
    /// Always in 0..<1. The centre itself gives 0.
    static func fraction(dx: Double, dy: Double) -> Double {
        guard dx.isFinite, dy.isFinite, dx != 0 || dy != 0 else { return 0 }
        // atan2(dx, -dy) is 0 straight up and grows clockwise.
        var f = atan2(dx, -dy) / (2 * Double.pi)
        if f < 0 { f += 1 }
        if f >= 1 || f.isNaN { return 0 }
        return f
    }
}
