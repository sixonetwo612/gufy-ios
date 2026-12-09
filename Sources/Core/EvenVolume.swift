import Foundation

// Batch 8 (L1): even volume across songs. Pure maths, no audio here; Sound/EqualizerTap.swift applies it.
enum EvenVolume {
    static let targetLUFS = -14.0
    static let minDB = -12.0
    static let maxDB = 6.0

    // The gain in dB that brings a song measured at `lufs` to `target`: target - lufs,
    // clamped to minDB...maxDB. nil (not measured) -> 0.
    // Examples (target -14): -14 -> 0, -20 -> 6, -30 -> 6, -8 -> -6, 0 -> -12, nil -> 0.
    //   target -16, lufs -10 -> -6.
    static func gainDB(lufs: Double?, target: Double = targetLUFS) -> Double {
        guard let lufs else { return 0 }
        return min(max(target - lufs, minDB), maxDB)
    }

    // The linear amplitude factor for a gain in dB: 10^(db / 20).
    // Examples: 0 -> 1, 6 -> 1.9953 (±0.001), -6 -> 0.5012, -12 -> 0.2512.
    static func factor(db: Double) -> Float {
        Float(pow(10.0, db / 20.0))
    }
}
