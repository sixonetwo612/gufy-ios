import Foundation

// Batch 9b (B4): the sleep soundbed's generated sound (SoundbedMath.swift has the volume envelope).
/// (B4) A mono noise source for the soundbed. Deterministic for a seed, no allocation after init (audio thread).
/// Rules: every sample is within -1...1; over any 1 s the RMS is between 0.05 and 0.3; no DC (the mean of 10 s
/// is within ±0.02). `.noise` = brown noise (leaky integrated white noise); `.rain` = pink-ish noise with sparse
/// soft drops (short decaying bursts, a few dozen per second, random level).
struct SoundbedNoise {
    let kind: SoundbedKind
    let sampleRate: Double

    init(kind: SoundbedKind, seed: UInt64, sampleRate: Double) {
        self.kind = kind
        self.sampleRate = sampleRate
        // TODO(B4)
    }

    mutating func fill(_ out: UnsafeMutablePointer<Float>, count: Int) {
        out.update(repeating: 0, count: count) // TODO(B4)
    }
}
