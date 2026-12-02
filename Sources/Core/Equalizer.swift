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
    var b0: Double
    var b1: Double
    var b2: Double
    var a1: Double
    var a2: Double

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
    // The preamp can lower or raise the volume. Above 0 dB the limiter keeps loud parts from crackling.
    static let preampRange: ClosedRange<Double> = -12...12
    // Frames over which new filter settings fade in (about 21 ms at 48 kHz).
    static let rampFrames = 1024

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
        return BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    // The volume factor for a preamp in dB.
    static func linearGain(db: Double) -> Double {
        return pow(10.0, db / 20.0)
    }

    // MARK: response curve

    // How loud one filter is at one frequency, in dB (the size of its response at that pitch).
    static func magnitudeDB(_ c: BiquadCoefficients, frequency: Double, sampleRate: Double) -> Double {
        let w = 2.0 * Double.pi * frequency / sampleRate
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = c.b0 + c.b1 * c1 + c.b2 * c2
        let ni = -(c.b1 * s1 + c.b2 * s2)
        let dr = 1 + c.a1 * c1 + c.a2 * c2
        let di = -(c.a1 * s1 + c.a2 * s2)
        let num = nr * nr + ni * ni
        let den = dr * dr + di * di
        if num <= 0 || den <= 0 { return 0 }
        return 10.0 * log10(num / den)
    }

    // The highest point of all the filters added together (never below 0). Not for the audio thread.
    static func curvePeakDB(filters: [EQFilter], sampleRate: Double = 48000) -> Double {
        let used = Array(filters.prefix(maxSections)).filter { $0.gain != 0 }
        if used.isEmpty { return 0 }
        let coeffs = used.map { coefficients(kind: $0.kind, frequency: $0.frequency, gainDB: $0.gain, q: $0.q, sampleRate: sampleRate) }
        var frequencies = (0..<512).map { 20.0 * pow(1000.0, Double($0) / 511.0) }
        frequencies.append(contentsOf: used.map { $0.frequency })
        var peak = 0.0
        for f in frequencies where f < sampleRate * 0.49 {
            var total = 0.0
            for c in coeffs { total += magnitudeDB(c, frequency: f, sampleRate: sampleRate) }
            peak = max(peak, total)
        }
        return peak
    }

    // The preamp that really gets used. The part at or below 0 dB gets automatic headroom (never above
    // minus the curve's peak, so the EQ boost alone cannot go over full scale). Any boost above 0 dB
    // is added on top, and the limiter catches what gets too loud.
    static func safePreampDB(filters: [EQFilter], preampDB: Double) -> Double {
        return min(min(preampDB, 0), -curvePeakDB(filters: filters)) + max(preampDB, 0)
    }

    // MARK: limiter

    // The peak limiter's ceiling: -1 dBFS.
    static let limiterThreshold: Float = 0.891251

    // How fast the limiter lets go after a loud part (150 ms), as a per-frame step.
    static func limiterRelease(sampleRate: Double) -> Float {
        return Float(1 - exp(-1 / (0.15 * sampleRate)))
    }

    // A peak limiter over all channels together (so the stereo picture does not shift). Audio thread safe.
    //  channels: one pointer per channel, all with at least `count` frames; edited in place
    //  gain: one Float that holds the current volume factor (1 = untouched), kept between calls
    // It clamps down at once when the loudest channel passes the ceiling and slowly comes back up.
    // The soft limiter then runs as a last backstop.
    static func limit(channels: UnsafePointer<UnsafeMutablePointer<Float>>, channelCount: Int, count: Int,
                      gain: UnsafeMutablePointer<Float>, release: Float) {
        let t = limiterThreshold
        var g = gain.pointee
        for i in 0..<count {
            var peak: Float = 0
            for c in 0..<channelCount { peak = max(peak, abs(channels[c][i])) }
            let target: Float = peak > t ? t / peak : 1
            if target < g {
                g = target
            } else {
                g += (target - g) * release
            }
            for c in 0..<channelCount { channels[c][i] = softLimit(channels[c][i] * g) }
        }
        gain.pointee = g
    }

    // A soft ceiling: untouched up to -1 dB, then bends smoothly towards 1 and never passes it.
    static func softLimit(_ x: Float) -> Float {
        let t: Float = 0.891251
        let a = abs(x)
        if a <= t { return x }
        let v = t + (1 - t) * tanh((a - t) / (1 - t))
        return x < 0 ? -v : v
    }

    // MARK: processing (audio thread safe: raw pointers only, nothing is allocated)

    // The settings are one block of Double: `slots` sections of 5 numbers (b0 b1 b2 a1 a2),
    // then the preamp as a plain factor. Slot i always belongs to filter i.
    static func paramCount(slots: Int) -> Int { return slots * 5 + 1 }

    // Writes one slot's coefficients (identity for a flat or unusable filter).
    static func writeSlot(_ out: UnsafeMutablePointer<Double>, kind: EQBandKind, frequency: Double,
                          gainDB: Double, q: Double, sampleRate: Double) {
        let c: BiquadCoefficients = gainDB == 0
            ? .identity
            : coefficients(kind: kind, frequency: frequency, gainDB: gainDB, q: q, sampleRate: sampleRate)
        out[0] = c.b0
        out[1] = c.b1
        out[2] = c.b2
        out[3] = c.a1
        out[4] = c.a2
    }

    // Makes every slot a pass-through and the volume 1.
    static func writeFlat(_ params: UnsafeMutablePointer<Double>, slots: Int) {
        for s in 0..<slots {
            let p = params + s * 5
            p[0] = 1; p[1] = 0; p[2] = 0; p[3] = 0; p[4] = 0
        }
        params[slots * 5] = 1
    }

    private static func isIdentity(_ p: UnsafePointer<Double>) -> Bool {
        return p[0] == 1 && p[1] == 0 && p[2] == 0 && p[3] == 0 && p[4] == 0
    }

    private static func isZero(_ p: UnsafePointer<Double>) -> Bool {
        return p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 0 && p[4] == 0
    }

    // True when nothing is filtered and the volume is untouched, so the audio can pass as it is.
    static func isFlat(current: UnsafePointer<Double>, slots: Int, rampLeft: Int) -> Bool {
        if rampLeft > 0 || current[slots * 5] != 1 { return false }
        for s in 0..<slots where !isIdentity(current + s * 5) { return false }
        return true
    }

    // Starts a fade from `current` to `target`: sets the per-frame step. Returns the frames left to fade.
    static func beginRamp(current: UnsafePointer<Double>, target: UnsafePointer<Double>,
                          step: UnsafeMutablePointer<Double>, slots: Int) -> Int {
        let n = paramCount(slots: slots)
        var same = true
        for j in 0..<n {
            step[j] = (target[j] - current[j]) / Double(rampFrames)
            if target[j] != current[j] { same = false }
        }
        return same ? 0 : rampFrames
    }

    // Moves `current` forward by `frames` along the fade. Returns the frames still left.
    static func advanceRamp(current: UnsafeMutablePointer<Double>, step: UnsafeMutablePointer<Double>,
                            target: UnsafePointer<Double>, slots: Int, rampLeft: Int, frames: Int) -> Int {
        if rampLeft <= 0 { return 0 }
        let n = paramCount(slots: slots)
        if frames >= rampLeft {
            for j in 0..<n {
                current[j] = target[j]
                step[j] = 0
            }
            return 0
        }
        for j in 0..<n { current[j] += step[j] * Double(frames) }
        return rampLeft - frames
    }

    // Runs one channel through all the slots, in place. The limiter (EQMath.limit) runs afterwards on all channels.
    //  current/step: the settings at the first frame and how much each number moves per frame
    //  rampLeft: how many more frames the fade lasts (0 = settings are steady)
    //  state: `slots` blocks of 2 Doubles (the filter memory), kept between calls
    // Slots that are pass-through are skipped and their memory cleared; no other slot is affected.
    // Transposed direct form II. This does not change `current`: call advanceRamp after all channels.
    static func processChannelRamped(samples: UnsafeMutablePointer<Float>, count: Int,
                                     current: UnsafePointer<Double>, step: UnsafePointer<Double>,
                                     rampLeft: Int, state: UnsafeMutablePointer<Double>, slots: Int) {
        var working: UInt32 = 0
        for s in 0..<slots {
            let steady = rampLeft == 0 || isZero(step + s * 5)
            if isIdentity(current + s * 5) && steady {
                state[s * 2] = 0
                state[s * 2 + 1] = 0
            } else {
                working |= UInt32(1) << UInt32(s)
            }
        }
        let gainIndex = slots * 5
        let g0 = current[gainIndex]
        let gs = rampLeft > 0 ? step[gainIndex] : 0
        for i in 0..<count {
            let k = Double(i < rampLeft ? i : rampLeft)
            var x = Double(samples[i]) * (g0 + gs * k)
            var s = 0
            while s < slots {
                if working & (UInt32(1) << UInt32(s)) != 0 {
                    let c = current + s * 5
                    let d = step + s * 5
                    let b0 = c[0] + d[0] * k
                    let b1 = c[1] + d[1] * k
                    let b2 = c[2] + d[2] * k
                    let a1 = c[3] + d[3] * k
                    let a2 = c[4] + d[4] * k
                    let z1 = state[s * 2]
                    let z2 = state[s * 2 + 1]
                    let y = b0 * x + z1
                    state[s * 2] = b1 * x - a1 * y + z2
                    state[s * 2 + 1] = b2 * x - a2 * y
                    x = y
                }
                s += 1
            }
            samples[i] = Float(x)
        }
    }

    // Convenience for tests: filters in, filtered copy of the samples out (no fade: it starts at the targets).
    static func filtered(_ input: [Float], filters: [EQFilter], preampDB: Double = 0, sampleRate: Double) -> [Float] {
        var stream = EQStream(sampleRate: sampleRate)
        stream.snap(filters: filters, preampDB: preampDB)
        return stream.process(input)
    }
}

// A small test-friendly wrapper around the audio-thread functions above (it holds ordinary arrays).
struct EQStream {
    let sampleRate: Double
    let slots = EQMath.maxSections
    var current: [Double]
    var target: [Double]
    var step: [Double]
    var state: [Double]
    var rampLeft = 0
    var limiter: EQLimiter

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        limiter = EQLimiter(sampleRate: sampleRate)
        let n = EQMath.paramCount(slots: EQMath.maxSections)
        current = [Double](repeating: 0, count: n)
        target = current
        step = current
        state = [Double](repeating: 0, count: EQMath.maxSections * 2)
        current.withUnsafeMutableBufferPointer { EQMath.writeFlat($0.baseAddress!, slots: EQMath.maxSections) }
        target = current
    }

    private mutating func write(filters: [EQFilter], preampDB: Double) {
        let slots = self.slots, sampleRate = self.sampleRate
        target.withUnsafeMutableBufferPointer { t in
            EQMath.writeFlat(t.baseAddress!, slots: slots)
            for (i, f) in filters.prefix(slots).enumerated() {
                EQMath.writeSlot(t.baseAddress! + i * 5, kind: f.kind, frequency: f.frequency,
                                 gainDB: f.gain, q: f.q, sampleRate: sampleRate)
            }
            t[slots * 5] = EQMath.linearGain(db: preampDB)
        }
    }

    // New settings that take effect at once.
    mutating func snap(filters: [EQFilter], preampDB: Double) {
        write(filters: filters, preampDB: preampDB)
        current = target
        step = [Double](repeating: 0, count: step.count)
        rampLeft = 0
    }

    // New settings that fade in over `EQMath.rampFrames` frames.
    mutating func retarget(filters: [EQFilter], preampDB: Double) {
        write(filters: filters, preampDB: preampDB)
        let slots = self.slots
        rampLeft = current.withUnsafeBufferPointer { c in
            target.withUnsafeBufferPointer { t in
                step.withUnsafeMutableBufferPointer { s in
                    EQMath.beginRamp(current: c.baseAddress!, target: t.baseAddress!, step: s.baseAddress!, slots: slots)
                }
            }
        }
    }

    mutating func process(_ input: [Float]) -> [Float] {
        if input.isEmpty { return input }
        var out = input
        let count = out.count
        let left = rampLeft
        let slots = self.slots
        out.withUnsafeMutableBufferPointer { o in
            current.withUnsafeBufferPointer { c in
                step.withUnsafeBufferPointer { s in
                    state.withUnsafeMutableBufferPointer { st in
                        EQMath.processChannelRamped(samples: o.baseAddress!, count: count, current: c.baseAddress!,
                                                    step: s.baseAddress!, rampLeft: left, state: st.baseAddress!,
                                                    slots: slots)
                    }
                }
            }
        }
        rampLeft = current.withUnsafeMutableBufferPointer { c in
            step.withUnsafeMutableBufferPointer { s in
                target.withUnsafeBufferPointer { t in
                    EQMath.advanceRamp(current: c.baseAddress!, step: s.baseAddress!, target: t.baseAddress!,
                                       slots: slots, rampLeft: left, frames: count)
                }
            }
        }
        out = limiter.process([out])[0]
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

    // Rounds a preamp to the 0.5 dB steps and keeps it in -12...+12.
    static func snappedPreamp(_ db: Double) -> Double {
        let stepped = (db / EQMath.gainStep).rounded() * EQMath.gainStep
        return min(EQMath.preampRange.upperBound, max(EQMath.preampRange.lowerBound, stepped))
    }

    // Rounds a gain to the 0.5 dB steps and keeps it in range.
    static func snapped(_ db: Double) -> Double {
        let stepped = (db / EQMath.gainStep).rounded() * EQMath.gainStep
        return min(EQMath.gainRange.upperBound, max(EQMath.gainRange.lowerBound, stepped))
    }
}

// A test-friendly wrapper around EQMath.limit (it holds ordinary arrays; the audio thread uses EQMath.limit directly).
struct EQLimiter {
    var gain: Float = 1
    let release: Float

    init(sampleRate: Double) {
        release = EQMath.limiterRelease(sampleRate: sampleRate)
    }

    // One array per channel (all the same length). Returns the limited copy; the gain carries over to the next call.
    mutating func process(_ channels: [[Float]]) -> [[Float]] {
        guard let count = channels.first?.count, count > 0 else { return channels }
        var out = channels
        var pointers: [UnsafeMutablePointer<Float>] = []
        for c in 0..<out.count {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
            p.initialize(from: out[c], count: count)
            pointers.append(p)
        }
        pointers.withUnsafeBufferPointer { ptrs in
            EQMath.limit(channels: ptrs.baseAddress!, channelCount: ptrs.count, count: count, gain: &gain, release: release)
        }
        for c in 0..<out.count {
            out[c] = Array(UnsafeBufferPointer(start: pointers[c], count: count))
            pointers[c].deallocate()
        }
        return out
    }
}
