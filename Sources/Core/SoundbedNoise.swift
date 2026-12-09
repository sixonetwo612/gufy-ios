import Foundation

// Batch 9b (B4): the sleep soundbed's generated sound (SoundbedMath.swift has the volume envelope).
/// (B4) A mono noise source for the soundbed. Deterministic for a seed, no allocation after init (audio thread).
/// Rules: every sample is within -1...1; over any 1 s the RMS is between 0.05 and 0.3; no DC (the mean of 10 s
/// is within ±0.02). `.noise` = brown noise (leaky integrated white noise); `.rain` = pink-ish noise with sparse
/// soft drops (short decaying bursts, a few dozen per second, random level).
struct SoundbedNoise {
    let kind: SoundbedKind
    let sampleRate: Double

    // Small seeded random generator (SplitMix64): same seed, same numbers, nothing allocated.
    private var state: UInt64
    // Brown noise: the one running value, the leak (keeps it from drifting) and the input scale.
    private var brown: Float = 0
    private let leak: Float
    private let brownGain: Float
    // Pink noise: three running filters (Paul Kellet's cheap pink filter).
    private var p0: Float = 0
    private var p1: Float = 0
    private var p2: Float = 0
    // Rain drops: the current drop loudness, how fast it dies away, and the chance of a new drop per sample.
    private var drop: Float = 0
    private let dropDecay: Float
    private let dropChance: Double

    init(kind: SoundbedKind, seed: UInt64, sampleRate: Double) {
        self.kind = kind
        self.sampleRate = sampleRate
        state = seed
        // Leak corner about 35 Hz; the gain is chosen so the loudness (RMS) is about 0.12 at any sample rate.
        let a = exp(-2 * Double.pi * 35 / sampleRate)
        leak = Float(a)
        brownGain = Float(0.12 * (1 - a * a).squareRoot() / 0.57735)
        dropDecay = Float(exp(-1 / (0.012 * sampleRate)))   // a drop dies away in about 12 ms
        dropChance = 30 / sampleRate                         // about 30 drops a second
    }

    private mutating func nextBits() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    // White noise in -1 ..< 1.
    private mutating func white() -> Float {
        Float(nextBits() >> 40) / 8_388_608 - 1
    }

    mutating func fill(_ out: UnsafeMutablePointer<Float>, count: Int) {
        guard count > 0 else { return }
        switch kind {
        case .noise:
            for i in 0..<count {
                brown = leak * brown + brownGain * white()
                out[i] = max(-1, min(1, brown))
            }
        case .rain:
            for i in 0..<count {
                let w = white()
                p0 = 0.99765 * p0 + w * 0.0990460
                p1 = 0.96300 * p1 + w * 0.2965164
                p2 = 0.57000 * p2 + w * 1.0526913
                let pink = (p0 + p1 + p2 + w * 0.1848) * 0.04
                // A new soft drop now and then, with a random loudness.
                if Double(nextBits() >> 11) / 9_007_199_254_740_992 < dropChance {
                    let level = 0.3 + 0.7 * Float(nextBits() >> 40) / 16_777_216
                    drop = min(0.5, drop + 0.4 * level)
                }
                drop *= dropDecay
                out[i] = max(-1, min(1, pink + drop * white()))
            }
        }
    }
}
