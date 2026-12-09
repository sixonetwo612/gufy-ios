import Foundation

// Batch 8 (L5): where the AutoMix point sits on the Now Playing progress bar.
enum MixPointMath {
    // mixAt and duration in song seconds. nil when mixAt is nil or duration <= 0; else mixAt / duration clamped to 0...1.
    // Examples: (90, 180) -> 0.5, (200, 180) -> 1, (-5, 180) -> 0, (nil, 180) -> nil, (90, 0) -> nil.
    static func fraction(mixAt: Double?, duration: Double) -> Double? {
        guard let mixAt, duration > 0 else { return nil }
        return min(max(mixAt / duration, 0), 1)
    }
}
