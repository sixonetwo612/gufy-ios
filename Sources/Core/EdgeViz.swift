import Foundation

// The mini player edge visualizer: everything that is plain maths, so it can be unit tested.
// Ported from the desktop player (secret_player: edge_viz_math.rs, visualizer.rs, edge_viz_settings.rs).
// No UIKit or SwiftUI in here. The drawing lives in Sources/App/Visualizer.

// MARK: looks and settings

// The looks the user can pick. `shuffle` moves through the six real looks by itself.
enum EdgeVizStyle: String, Codable, CaseIterable, Equatable {
    case off, milkLine, mist, pearls, silk, breath, frostPeaks, shuffle

    // The plain name shown in Settings.
    var displayName: String {
        switch self {
        case .off: return "Off"
        case .milkLine: return "Milk line"
        case .mist: return "Mist"
        case .pearls: return "Pearls"
        case .silk: return "Silk"
        case .breath: return "Breath"
        case .frostPeaks: return "Frost peaks"
        case .shuffle: return "Shuffle"
        }
    }

    // The number the drawing code uses for a real look (0 = nothing, 1 ... 6 = the six looks).
    var shaderIndex: Float {
        switch self {
        case .off, .shuffle: return 0
        case .milkLine: return 1
        case .mist: return 2
        case .pearls: return 3
        case .silk: return 4
        case .breath: return 5
        case .frostPeaks: return 6
        }
    }
}

// What the user chose. Saved as JSON. Defaults: off, normal strength, take the cover's colour.
struct EdgeVizSettings: Codable, Equatable {
    var style: EdgeVizStyle = .off
    var intensity: Double = 1.0
    var tint: Bool = true

    static let intensityRange: ClosedRange<Double> = 0...2
    static let intensityStep = 0.05

    // Keeps the strength inside 0...2 on steps of 0.05 (an old or hand-edited file cannot break the drawing).
    var cleaned: EdgeVizSettings {
        var s = self
        let clamped = min(max(s.intensity, 0), 2)
        s.intensity = (clamped / Self.intensityStep).rounded() * Self.intensityStep
        return s
    }
}

// MARK: the maths

enum EdgeMath {
    static let columns = 24
    static let bands = 8
    // Below this, a column or the breath counts as resting.
    static let restLevel: Float = 0.002

    // 8 band levels spread over `columns` columns by straight-line interpolation.
    // First column is exactly bands[0], last exactly bands[7].
    static func spreadBands(_ bands: [Float], columns: Int) -> [Float] {
        if columns <= 0 { return [] }
        if columns == 1 { return [bands[0]] }
        let last = Self.bands - 1
        var result = [Float]()
        result.reserveCapacity(columns)
        for i in 0..<columns {
            let p = Float(i) * Float(last) / Float(columns - 1)
            let k = min(Int(p.rounded(.down)), last - 1)
            let f = p - Float(k)
            result.append(bands[k] + (bands[k + 1] - bands[k]) * f)
        }
        return result
    }

    // Smoothly moves `current` towards `target`. dt (seconds) is clamped to 0...0.1; the rate is
    // `attack` when rising and `release` when falling.
    static func follow(_ current: Float, _ target: Float, dt: Float, attack: Float, release: Float) -> Float {
        let step = min(max(dt, 0), 0.1)
        let rate = target > current ? attack : release
        return current + (target - current) * (1 - exp(-rate * step))
    }

    // Overall loudness: root mean square of the 8 bands, kept in 0...1.
    static func loudness(_ bands: [Float]) -> Float {
        var sum: Float = 0
        for b in bands.prefix(Self.bands) { sum += b * b }
        return min(max((sum / Float(Self.bands)).squareRoot(), 0), 1)
    }

    // Turns a raw level into the height that is drawn: (level * strength, capped at 1) ^ 0.75.
    static func shape(_ level: Float, intensity: Float) -> Float {
        let x = min(min(max(level, 0), 1) * min(max(intensity, 0), 2), 1)
        return pow(x, 0.75)
    }
}

// The smoothed numbers the drawing keeps between frames.
struct EdgeState: Equatable {
    var columns = [Float](repeating: 0, count: EdgeMath.columns)
    var breath: Float = 0     // smoothed loudness, 0...1
    var phase: Float = 0      // slow drift for Mist and Silk, always 0..<1

    // Moves one frame on. While playing the columns follow the band levels; while paused they follow 0.
    mutating func step(bands: [Float], playing: Bool, dt: Float, intensity: Float) {
        let spread = EdgeMath.spreadBands(bands, columns: EdgeMath.columns)
        for i in 0..<EdgeMath.columns {
            let target: Float = playing ? EdgeMath.shape(spread[i], intensity: intensity) : 0
            columns[i] = EdgeMath.follow(columns[i], target, dt: dt, attack: 18, release: 6)
        }
        let breathTarget: Float = playing ? EdgeMath.loudness(bands) : 0
        breath = EdgeMath.follow(breath, breathTarget, dt: dt, attack: 8, release: 3)
        let moved = phase + dt * (0.35 + 0.65 * breath)
        phase = moved - moved.rounded(.down)    // wrapped into 0..<1
    }

    // True when everything is below 0.002, so the drawing can stop asking for frames.
    var atRest: Bool {
        for c in columns where c >= EdgeMath.restLevel { return false }
        return breath < EdgeMath.restLevel
    }

    // The calm still picture for Reduce Motion: even columns, a gentle breath.
    static let still = EdgeState(columns: [Float](repeating: 0.25, count: EdgeMath.columns), breath: 0.3, phase: 0)
}

// MARK: the 8-band meter (Goertzel)

// Measures 8 frequency bands of the audio, for the edge line. Made to run on the audio thread:
// every buffer is raw memory allocated in `init` (never on the audio thread), and `feed` does no
// allocation, no locking and no Swift arrays.
//
// Mono samples collect (with the Hann weight already applied) until 1024 are in; then the 8 band
// levels are worked out, 0...1 each. `feed` may be called with any number of frames per call.
struct BandMeter {
    static let window = 1024
    static let frequencies: [Float] = [60, 150, 350, 800, 1800, 4000, 8000, 14000]

    private let samples: UnsafeMutablePointer<Float>       // window, already weighted by the Hann table
    private let hann: UnsafeMutablePointer<Float>
    private let coefficients: UnsafeMutablePointer<Float>  // 2*cos(w) per band
    private var filled = 0
    // Low (bands 0-1), mid (2-4) and treble (5-7): the bands' summed linear amplitudes of the last finished
    // window, which the full-screen Milk picture reads (the desktop's `energies`).
    private(set) var energies = SIMD3<Float>(repeating: 0)

    init(sampleRate: Float) {
        let n = Self.window
        samples = UnsafeMutablePointer<Float>.allocate(capacity: n)
        samples.initialize(repeating: 0, count: n)
        hann = UnsafeMutablePointer<Float>.allocate(capacity: n)
        for i in 0..<n {
            hann[i] = 0.5 - 0.5 * cos(2 * Float.pi * Float(i) / Float(n - 1))
        }
        coefficients = UnsafeMutablePointer<Float>.allocate(capacity: EdgeMath.bands)
        let rate = max(sampleRate, 1)
        for band in 0..<EdgeMath.bands {
            // Each frequency is held below 0.45 x the sample rate.
            let frequency = min(Self.frequencies[band], rate * 0.45)
            coefficients[band] = 2 * cos(2 * Float.pi * frequency / rate)
        }
    }

    // Frees the memory. Call once, off the audio thread, when the tap goes away.
    func deallocate() {
        samples.deallocate()
        hann.deallocate()
        coefficients.deallocate()
    }

    // Forget half-collected samples (a new song or a seek).
    mutating func reset() { filled = 0 }

    // Adds one mono sample. Returns true when a window just completed; the 8 levels are then in `levels`.
    mutating func feed(_ sample: Float, levels: UnsafeMutablePointer<Float>) -> Bool {
        samples[filled] = sample * hann[filled]
        filled += 1
        if filled < Self.window { return false }
        filled = 0
        computeLevels(into: levels)
        return true
    }

    // Adds a block of frames (one pointer per channel, the channels averaged to mono).
    // Returns true when at least one window completed (the levels are those of the last one).
    mutating func feed(channels: UnsafePointer<UnsafeMutablePointer<Float>>, channelCount: Int, frames: Int,
                       levels: UnsafeMutablePointer<Float>) -> Bool {
        if channelCount < 1 { return false }
        let scale = 1 / Float(channelCount)
        var done = false
        var frame = 0
        while frame < frames {
            var sum: Float = 0
            var c = 0
            while c < channelCount {
                sum += channels[c][frame]
                c += 1
            }
            if feed(sum * scale, levels: levels) { done = true }
            frame += 1
        }
        return done
    }

    private mutating func computeLevels(into levels: UnsafeMutablePointer<Float>) {
        let count = Self.window
        var sums = SIMD3<Float>(repeating: 0)
        for band in 0..<EdgeMath.bands {
            let coefficient = coefficients[band]
            var previous: Float = 0
            var before: Float = 0
            for i in 0..<count {
                let current = samples[i] + coefficient * previous - before
                before = previous
                previous = current
            }
            let power = previous * previous + before * before - coefficient * previous * before
            // The Hann window halves a steady tone's amplitude, hence 4 instead of 2.
            let amplitude = 4 * max(power, 0).squareRoot() / Float(count)
            let decibels = 20 * log10(amplitude + 1e-6) + 2.5 * Float(band)
            levels[band] = min(max((decibels + 56) / 44, 0), 1)
            sums[band < 2 ? 0 : (band < 5 ? 1 : 2)] += amplitude
        }
        energies = sums
    }

    // For tests and tools: the levels of a stretch of mono audio (the first 1024 samples; fewer are padded with silence).
    static func levels(of mono: [Float], sampleRate: Float) -> [Float] {
        var meter = BandMeter(sampleRate: sampleRate)
        defer { meter.deallocate() }
        let out = UnsafeMutablePointer<Float>.allocate(capacity: EdgeMath.bands)
        out.initialize(repeating: 0, count: EdgeMath.bands)
        defer { out.deallocate() }
        var done = false
        for i in 0..<window {
            let s = i < mono.count ? mono[i] : 0
            if meter.feed(s, levels: out) { done = true }
        }
        _ = done
        return (0..<EdgeMath.bands).map { out[$0] }
    }
}

// Eight levels (0...1) squeezed into one 64-bit number, a byte each, so the audio thread can hand
// them over in a single atomic store.
enum EdgeLevelsPacking {
    static func pack(_ levels: UnsafePointer<Float>) -> UInt64 {
        var word: UInt64 = 0
        for band in 0..<EdgeMath.bands {
            let byte = UInt64((min(max(levels[band], 0), 1) * 255).rounded())
            word |= byte << UInt64(8 * band)
        }
        return word
    }

    static func unpack(_ word: UInt64) -> [Float] {
        (0..<EdgeMath.bands).map { Float((word >> UInt64(8 * $0)) & 0xFF) / 255 }
    }
}

// MARK: changing look: cross-blend and shuffle

// Cross-blends from one look into the next over 2.5 seconds.
struct EdgeVizBlend: Equatable {
    static let duration: Float = 2.5

    private(set) var from: EdgeVizStyle
    private(set) var to: EdgeVizStyle
    private var elapsed: Float

    // Starts settled on one look.
    init(look: EdgeVizStyle) {
        from = look
        to = look
        elapsed = Self.duration
    }

    // 0 at the start, 1 at the end, easing in and out: t=0.25 gives 0.15625, t=0.5 gives 0.5.
    static func smoothstep(_ t: Float) -> Float {
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    // How much of `to` is mixed in now (the rest is `from`).
    var weight: Float { Self.smoothstep(elapsed / Self.duration) }
    var isBlending: Bool { elapsed < Self.duration && from != to }

    // Starts blending towards a new look. Changing mind halfway starts from whichever look is nearer.
    mutating func setTarget(_ look: EdgeVizStyle) {
        if look == to { return }
        if isBlending && weight > 0.5 { from = to }
        else if !isBlending { from = to }
        to = look
        elapsed = 0
    }

    mutating func advance(by dt: Float) {
        if elapsed >= Self.duration { return }
        elapsed += max(dt, 0)
        if elapsed >= Self.duration { finish() }
    }

    // Jumps to the end (Reduce Motion: no animated change).
    mutating func finish() {
        elapsed = Self.duration
        from = to
    }
}

// Shuffle: the six looks in a fixed order, moving on at each new song and every 45 seconds.
// Two neighbours in the order are never the same look, so it never repeats back to back.
struct EdgeVizShuffle: Equatable {
    static let order: [EdgeVizStyle] = [.milkLine, .silk, .pearls, .mist, .frostPeaks, .breath]
    static let interval: Float = 45

    private(set) var index = 0
    private var sinceChange: Float = 0

    var current: EdgeVizStyle { Self.order[index] }

    // Moves to the next look at once and restarts the 45 seconds.
    mutating func next() -> EdgeVizStyle {
        index = (index + 1) % Self.order.count
        sinceChange = 0
        return current
    }

    // Time passes (only while the line is on screen). Returns the new look when the 45 seconds ran out.
    mutating func advance(by dt: Float) -> EdgeVizStyle? {
        sinceChange += max(dt, 0)
        if sinceChange >= Self.interval { return next() }
        return nil
    }
}

// Puts the setting, the shuffle and the blend together. The drawing asks it which two looks to mix.
struct EdgeVizDirector: Equatable {
    private(set) var style: EdgeVizStyle = .off
    private var shuffle = EdgeVizShuffle()
    private(set) var blend = EdgeVizBlend(look: .milkLine)

    // The user changed the look in Settings (or it is the first time).
    mutating func setStyle(_ new: EdgeVizStyle) {
        let wasOff = style == .off
        style = new
        switch new {
        case .off:
            break
        case .shuffle:
            if wasOff {
                shuffle = EdgeVizShuffle()
                blend = EdgeVizBlend(look: shuffle.current)
            } else {
                blend.setTarget(shuffle.current)
            }
        default:
            if wasOff { blend = EdgeVizBlend(look: new) } else { blend.setTarget(new) }
        }
    }

    // A new song started: Shuffle moves on.
    mutating func songChanged() {
        guard style == .shuffle else { return }
        blend.setTarget(shuffle.next())
    }

    mutating func advance(by dt: Float) {
        blend.advance(by: dt)
        if style == .shuffle, let look = shuffle.advance(by: dt) { blend.setTarget(look) }
    }

    // Reduce Motion: show the target look at once.
    mutating func finishBlend() { blend.finish() }
}
