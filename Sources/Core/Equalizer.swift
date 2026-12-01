import Foundation

// The equalizer's pure maths and settings. Nothing here touches audio hardware, so it is all testable.
// The filter maths is the RBJ Audio EQ Cookbook, the same as the desktop player (eq.rs).

enum EQBandKind: Int, Codable {
    case peak = 0
    case lowShelf = 1
    case highShelf = 2
}

// One filter: where it sits, how wide it is, what it does and how much it boosts or cuts.
struct EQFilter: Codable, Equatable {
    var kind: EQBandKind
    var frequency: Double
    var q: Double
    var gain: Double
}

// The five numbers of one biquad section (a0 is already divided out).
struct BiquadCoefficients: Equatable {
    var b0: Float
    var b1: Float
    var b2: Float
    var a1: Float
    var a2: Float

    // A section that changes nothing.
    static let identity = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
}

enum EQMath {
    static let bandFrequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandLabels: [String] = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    static let bandCount = 10
    static let defaultQ = 1.4
    static let gainRange: ClosedRange<Double> = -12...12
    static let gainStep = 0.5
    // Room for a headphone profile's filters in the audio side.
    static let maxSections = 10

    // The coefficients for one filter at one sample rate (cookbook formulas, worked in Double).
    static func coefficients(kind: EQBandKind, frequency: Double, gainDB: Double, q: Double, sampleRate: Double) -> BiquadCoefficients {
        // A filter at or above the top of the audio range would be unstable, so it does nothing.
        guard sampleRate > 0, frequency > 0, frequency < sampleRate * 0.49, q > 0 else { return .identity }
        let amplitude = pow(10.0, gainDB / 40.0)
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let alpha = sin(omega) / (2.0 * q)
        let cosine = cos(omega)
        let b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double
        switch kind {
        case .peak:
            b0 = 1 + alpha * amplitude
            b1 = -2 * cosine
            b2 = 1 - alpha * amplitude
            a0 = 1 + alpha / amplitude
            a1 = -2 * cosine
            a2 = 1 - alpha / amplitude
        case .lowShelf:
            let root = 2 * amplitude.squareRoot() * alpha
            b0 = amplitude * ((amplitude + 1) - (amplitude - 1) * cosine + root)
            b1 = 2 * amplitude * ((amplitude - 1) - (amplitude + 1) * cosine)
            b2 = amplitude * ((amplitude + 1) - (amplitude - 1) * cosine - root)
            a0 = (amplitude + 1) + (amplitude - 1) * cosine + root
            a1 = -2 * ((amplitude - 1) + (amplitude + 1) * cosine)
            a2 = (amplitude + 1) + (amplitude - 1) * cosine - root
        case .highShelf:
            let root = 2 * amplitude.squareRoot() * alpha
            b0 = amplitude * ((amplitude + 1) + (amplitude - 1) * cosine + root)
            b1 = -2 * amplitude * ((amplitude - 1) + (amplitude + 1) * cosine)
            b2 = amplitude * ((amplitude + 1) + (amplitude - 1) * cosine - root)
            a0 = (amplitude + 1) - (amplitude - 1) * cosine + root
            a1 = 2 * ((amplitude - 1) - (amplitude + 1) * cosine)
            a2 = (amplitude + 1) - (amplitude - 1) * cosine - root
        }
        return BiquadCoefficients(b0: Float(b0 / a0), b1: Float(b1 / a0), b2: Float(b2 / a0),
                                  a1: Float(a1 / a0), a2: Float(a2 / a0))
    }

    // The volume factor for a preamp in dB.
    static func linearGain(db: Double) -> Float {
        return Float(pow(10.0, db / 20.0))
    }

    // Runs one channel's samples through the whole cascade, in place.
    //  samples: the audio, `count` floats
    //  coefficients: `sections` blocks of 5 floats (b0 b1 b2 a1 a2)
    //  state: `sections` blocks of 2 floats (the filter memory), kept between calls
    //  preGain: the preamp as a plain factor
    // Transposed direct form II, then a clamp to -1...1. It allocates nothing, so the audio
    // thread can call it.
    static func processChannel(samples: UnsafeMutablePointer<Float>, count: Int,
                               coefficients: UnsafePointer<Float>, state: UnsafeMutablePointer<Float>,
                               sections: Int, preGain: Float) {
        if preGain != 1 {
            for i in 0..<count { samples[i] *= preGain }
        }
        var s = 0
        while s < sections {
            let c = coefficients + s * 5
            let b0 = c[0], b1 = c[1], b2 = c[2], a1 = c[3], a2 = c[4]
            var z1 = state[s * 2]
            var z2 = state[s * 2 + 1]
            for i in 0..<count {
                let x = samples[i]
                let y = b0 * x + z1
                z1 = b1 * x - a1 * y + z2
                z2 = b2 * x - a2 * y
                samples[i] = y
            }
            state[s * 2] = z1
            state[s * 2 + 1] = z2
            s += 1
        }
        for i in 0..<count {
            let v = samples[i]
            samples[i] = v > 1 ? 1 : (v < -1 ? -1 : v)
        }
    }

    // Convenience for tests: filters in, filtered copy of the samples out.
    static func filtered(_ input: [Float], filters: [EQFilter], preampDB: Double = 0, sampleRate: Double) -> [Float] {
        let active = Array(filters.prefix(maxSections))
        var coeffs = [Float](repeating: 0, count: max(5, active.count * 5))
        for (i, f) in active.enumerated() {
            let c = coefficients(kind: f.kind, frequency: f.frequency, gainDB: f.gain, q: f.q, sampleRate: sampleRate)
            coeffs[i * 5] = c.b0
            coeffs[i * 5 + 1] = c.b1
            coeffs[i * 5 + 2] = c.b2
            coeffs[i * 5 + 3] = c.a1
            coeffs[i * 5 + 4] = c.a2
        }
        var state = [Float](repeating: 0, count: max(2, active.count * 2))
        var out = input
        let sections = active.count
        let gain = linearGain(db: preampDB)
        if out.isEmpty { return out }
        out.withUnsafeMutableBufferPointer { o in
            coeffs.withUnsafeBufferPointer { c in
                state.withUnsafeMutableBufferPointer { s in
                    processChannel(samples: o.baseAddress!, count: o.count,
                                   coefficients: c.baseAddress!, state: s.baseAddress!,
                                   sections: sections, preGain: gain)
                }
            }
        }
        return out
    }
}

// MARK: presets

struct EQPreset: Equatable {
    let name: String
    let gains: [Double]
}

enum EQPresets {
    static let customName = "Custom"
    static let all: [EQPreset] = [
        EQPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Bass boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Treble boost", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        EQPreset(name: "Vocal", gains: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        EQPreset(name: "V shape", gains: [5, 4, 2, 0, -2, -2, 0, 2, 4, 5]),
    ]

    static func named(_ name: String) -> EQPreset? {
        return all.first { $0.name == name }
    }
}

// MARK: settings

// A headphone profile that replaced the bands.
struct EQHeadphone: Codable, Equatable {
    var name: String
    var preamp: Double
    var filters: [EQFilter]
}

// Everything the equalizer remembers. Saved as JSON in UserDefaults.
struct EQSettings: Codable, Equatable {
    var enabled = false
    var preset = "Flat"                 // a preset name, or "Custom"
    var gains = [Double](repeating: 0, count: EQMath.bandCount)
    var preamp = 0.0
    var headphone: EQHeadphone?         // when set, it is used instead of the bands (the bands stay saved)

    // The ten ordinary bands with the current gains.
    var bandFilters: [EQFilter] {
        return (0..<EQMath.bandCount).map { i in
            EQFilter(kind: .peak, frequency: EQMath.bandFrequencies[i], q: EQMath.defaultQ,
                     gain: i < gains.count ? gains[i] : 0)
        }
    }

    // The filters that actually run.
    var activeFilters: [EQFilter] {
        return headphone?.filters ?? bandFilters
    }

    var activePreamp: Double {
        return headphone?.preamp ?? preamp
    }

    // The line under "Equalizer" in Settings.
    var summary: String {
        if !enabled { return "Off" }
        if let h = headphone { return h.name }
        return preset
    }

    // Rounds a gain to the 0.5 dB steps and keeps it in range.
    static func snapped(_ db: Double) -> Double {
        let stepped = (db / EQMath.gainStep).rounded() * EQMath.gainStep
        return min(EQMath.gainRange.upperBound, max(EQMath.gainRange.lowerBound, stepped))
    }
}
