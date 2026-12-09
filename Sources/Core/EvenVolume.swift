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

// Batch 8 (B5 contract): the even-volume factor of one song, moved smoothly on the audio thread.
// A value type with no allocation, no locks and no Swift arrays, so EQTapContext can hold it and the
// tap's process callback can run it. Sound/EqualizerTap.swift applies it after the EQ filters and
// BEFORE the peak limiter (the limiter always stays the last gain stage, so a boost can never clip).
// Rules that must always hold (pinned by EvenGainRampTests):
// - frames <= 0, or from == to: the gain is `to` from the very first frame.
// - Otherwise frame k (0-based) of the ramp gets from + (to - from) * (k + 1) / frames, the last ramp
//   frame gets exactly `to`, and every frame after that stays exactly at `to` (no overshoot, no drift).
// - apply multiplies sample i of every channel by the gain for frame i; the ramp carries on across calls.
// - At unity (target 1 and no ramp left) apply leaves the samples untouched.
struct EvenGainRamp: Equatable {
    // How long a blend item takes to move from the previous song's level to its own.
    static let rampSeconds = 1.0

    private(set) var current: Float
    let target: Float
    private var step: Float
    private var left: Int

    // Example: from 0, to 1, frames 4 -> gains 0.25, 0.5, 0.75, 1, 1, 1 ...
    init(from: Float, to: Float, frames: Int) {
        target = to
        if frames <= 0 || from == to {
            current = to; step = 0; left = 0
        } else {
            current = from; step = (to - from) / Float(frames); left = frames
        }
    }

    // A ramp that starts at `factor` and stays there (non-blend items).
    init(steady factor: Float) { self.init(from: factor, to: factor, frames: 0) }

    var isUnity: Bool { left == 0 && current == 1 }

    // Frames for rampSeconds at a sample rate. Examples: 44100 -> 44100, 48000 -> 48000, 0 -> 0.
    static func rampFrames(sampleRate: Double) -> Int { max(0, Int(sampleRate * rampSeconds)) }

    mutating func apply(channels: UnsafePointer<UnsafeMutablePointer<Float>>, channelCount: Int, count: Int) {
        if isUnity { return }
        for i in 0..<count {
            if left > 0 {
                left -= 1
                current = left == 0 ? target : current + step
            }
            let g = current
            for c in 0..<channelCount { channels[c][i] *= g }
        }
    }
}
