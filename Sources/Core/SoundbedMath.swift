import Foundation

// Batch 9b: the sleep soundbed. When the sleep timer ends the last song, rain or soft noise fades in over the
// song's last `fadeInSeconds`, holds for the chosen minutes, then fades out and stops. Generated, no sound files.
enum SoundbedKind: String, CaseIterable, Identifiable {
    case rain, noise
    var id: String { rawValue }
    var label: String { self == .rain ? "Rain" : "Soft noise" }
}

enum SoundbedMath {
    static let fadeInSeconds = 20.0
    static let fadeOutSeconds = 30.0
    /// The soundbed's loudest level (0...1) against full-scale music.
    static let level: Float = 0.35

    /// (L2) The volume factor `t` seconds after the soundbed started, for a hold of `holdSeconds`.
    /// Fade-in over fadeInSeconds, then 1 for holdSeconds, then fade-out over fadeOutSeconds, then 0.
    /// Both fades follow smoothstep: with x the part of the fade done (0...1), fade-in = x*x*(3-2x) and
    /// fade-out = y*y*(3-2y) with y = 1 - x. Before 0: 0. Examples (hold 600): t 0 -> 0, 5 -> 0.15625, 10 -> 0.5,
    /// 20 -> 1, 620 -> 1, 627.5 -> 0.84375, 635 -> 0.5, 650 -> 0, 700 -> 0.
    static func gain(at t: Double, holdSeconds: Double) -> Float {
        guard t > 0 else { return 0 }
        if t < fadeInSeconds {
            let x = t / fadeInSeconds
            return Float(x * x * (3 - 2 * x))
        }
        let outStart = fadeInSeconds + holdSeconds
        if t <= outStart { return 1 }
        if t >= outStart + fadeOutSeconds { return 0 }
        let y = 1 - (t - outStart) / fadeOutSeconds
        return Float(y * y * (3 - 2 * y))
    }

    /// (L2) fadeInSeconds + holdSeconds + fadeOutSeconds.
    static func totalSeconds(holdSeconds: Double) -> Double {
        fadeInSeconds + holdSeconds + fadeOutSeconds
    }
}
