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

// How the edge moves. Calm follows the mood, Smooth bounce jumps on a beat and settles with a little
// spring, Punchy snaps to every hit.
enum EdgeVizMotion: String, Codable, CaseIterable, Equatable {
    case calm, smoothBounce, punchy, liquid, flow, snappy, elastic

    var displayName: String {
        switch self {
        case .calm: return "Calm"
        case .smoothBounce: return "Smooth bounce"
        case .punchy: return "Punchy"
        case .liquid: return "Liquid"
        case .flow: return "Flow"
        case .snappy: return "Snappy"
        case .elastic: return "Elastic"
        }
    }
}

// Where the edge's colour comes from.
enum EdgeVizColour: String, Codable, CaseIterable, Equatable {
    case cover, milk, twoTone, rainbow, neon, heat, silver

    var displayName: String {
        switch self {
        case .cover: return "Cover colour"
        case .milk: return "Milky white"
        case .twoTone: return "Two-tone"
        case .rainbow: return "Rainbow"
        case .neon: return "Neon"
        case .heat: return "Heat"
        case .silver: return "Silver"
        }
    }

    // True when the colour comes from the song's cover (so the cover has to be read).
    var usesCover: Bool { self == .cover || self == .twoTone }
}

// What the user chose. Saved as JSON. Defaults: off, normal strength, smooth bounce, the cover's colour.
// Every newer field has a default, so settings saved by an older version still load.
struct EdgeVizSettings: Codable, Equatable {
    var style: EdgeVizStyle = .off
    var intensity: Double = 1.0
    var motion: EdgeVizMotion = .smoothBounce
    var colour: EdgeVizColour = .cover
    var beatSync = true          // bounce on every beat, on time
    var kickGlow = true          // a soft glow on each kick
    var sparks = true            // sparks on big moments
    var voiceLine = true         // a second, thinner line that follows the singing
    var height: EdgeHeight = .medium
    var barLook: EdgeBarLook = .frosted
    var neonHex = EdgeHex.defaultNeon

    static let intensityRange: ClosedRange<Double> = 0...2
    static let intensityStep = 0.05

    init(style: EdgeVizStyle = .off, intensity: Double = 1.0,
         motion: EdgeVizMotion = .smoothBounce, colour: EdgeVizColour = .cover) {
        self.style = style
        self.intensity = intensity
        self.motion = motion
        self.colour = colour
    }

    // Older saves have no motion or colour, and a yes/no "tint" instead (no = milky white).
    private enum CodingKeys: String, CodingKey {
        case style, intensity, motion, colour, tint
        case beatSync, kickGlow, sparks, voiceLine, height, barLook, neonHex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = try c.decodeIfPresent(EdgeVizStyle.self, forKey: .style) ?? .off
        intensity = try c.decodeIfPresent(Double.self, forKey: .intensity) ?? 1.0
        motion = try c.decodeIfPresent(EdgeVizMotion.self, forKey: .motion) ?? .smoothBounce
        if let saved = try c.decodeIfPresent(EdgeVizColour.self, forKey: .colour) {
            colour = saved
        } else {
            colour = (try c.decodeIfPresent(Bool.self, forKey: .tint) ?? true) ? .cover : .milk
        }
        // The newer fields never fail the whole load: a missing or unknown value takes the default.
        beatSync = (try? c.decodeIfPresent(Bool.self, forKey: .beatSync)) ?? true
        kickGlow = (try? c.decodeIfPresent(Bool.self, forKey: .kickGlow)) ?? true
        sparks = (try? c.decodeIfPresent(Bool.self, forKey: .sparks)) ?? true
        voiceLine = (try? c.decodeIfPresent(Bool.self, forKey: .voiceLine)) ?? true
        height = (try? c.decodeIfPresent(EdgeHeight.self, forKey: .height)) ?? .medium
        barLook = (try? c.decodeIfPresent(EdgeBarLook.self, forKey: .barLook)) ?? .frosted
        neonHex = (try? c.decodeIfPresent(String.self, forKey: .neonHex)) ?? EdgeHex.defaultNeon
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(style, forKey: .style)
        try c.encode(intensity, forKey: .intensity)
        try c.encode(motion, forKey: .motion)
        try c.encode(colour, forKey: .colour)
        try c.encode(beatSync, forKey: .beatSync)
        try c.encode(kickGlow, forKey: .kickGlow)
        try c.encode(sparks, forKey: .sparks)
        try c.encode(voiceLine, forKey: .voiceLine)
        try c.encode(height, forKey: .height)
        try c.encode(barLook, forKey: .barLook)
        try c.encode(neonHex, forKey: .neonHex)
    }

    // Keeps the strength inside 0...2 on steps of 0.05 (an old or hand-edited file cannot break the drawing).
    var cleaned: EdgeVizSettings {
        var s = self
        let clamped = min(max(s.intensity, 0), 2)
        s.intensity = (clamped / Self.intensityStep).rounded() * Self.intensityStep
        if EdgeHex.parse(s.neonHex) == nil { s.neonHex = EdgeHex.defaultNeon }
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
    // How far each column has risen, as a fraction of the headroom, before the soft ceiling (may pass 1
    // for a moment when the bounce overshoots). `columns` is what is drawn, after the ceiling: always 0...1.
    var raw = [Float](repeating: 0, count: EdgeMath.columns)
    var velocity = [Float](repeating: 0, count: EdgeMath.columns)
    var columns = [Float](repeating: 0, count: EdgeMath.columns)
    var breath: Float = 0     // smoothed loudness, 0...1
    var phase: Float = 0      // slow drift for Mist and Silk, always 0..<1
    var average: Float = EdgeAutoLevel.reference    // slow average loudness, for the auto-level

    // Moves one frame on. While playing the columns follow the band levels with the chosen motion;
    // while paused they ease down to flat.
    // `pulse` (0...1) is the beat bounce: it lifts the columns for a moment, most in the middle.
    mutating func step(bands: [Float], playing: Bool, dt: Float, intensity: Float,
                       motion: EdgeVizMotion = .smoothBounce, pulse: Float = 0) {
        let spread = EdgeLayout.spreadMiddle(bands, columns: EdgeMath.columns)
        let before = raw
        let loudness = EdgeMath.loudness(bands)
        if playing { average = EdgeAutoLevel.step(average: average, loudness: loudness, dt: dt) }
        let gain = EdgeAutoLevel.gain(average: average)
        var mean: Float = 0
        for v in spread { mean += EdgeMath.shape(v, intensity: intensity) }
        mean /= Float(EdgeMath.columns)
        for i in 0..<EdgeMath.columns {
            if playing {
                let shaped = EdgeMath.shape(spread[i], intensity: intensity)
                var lean = EdgeMotionMath.shapeTarget(shaped, mean: mean, motion: motion)
                if motion == .flow { lean = EdgeMotionMath.flowTarget(own: lean, inner: before[EdgeLayout.innerColumn(of: i, columns: EdgeMath.columns)]) }
                let boost = pulse * EdgeLayout.pulseWeight(column: i, columns: EdgeMath.columns)
                let target = min((lean + boost) * gain, 1.3)
                let next = EdgeMotionMath.step(position: raw[i], velocity: velocity[i], target: target, dt: dt, motion: motion)
                raw[i] = next.position
                velocity[i] = next.velocity
            } else {
                raw[i] = EdgeMath.follow(raw[i], 0, dt: dt, attack: EdgeMotionMath.settleRate, release: EdgeMotionMath.settleRate)
                velocity[i] = 0
            }
            columns[i] = EdgeSoftCeiling.apply(raw[i] * EdgeLiquid.headroom, headroom: EdgeLiquid.headroom) / EdgeLiquid.headroom
        }
        let breathTarget: Float = playing ? loudness : 0
        breath = EdgeMath.follow(breath, breathTarget, dt: dt, attack: 8, release: 3)
        let moved = phase + dt * (0.35 + 0.65 * breath)
        phase = moved - moved.rounded(.down)    // wrapped into 0..<1
    }

    // True when everything is flat and still, so the drawing can stop asking for frames.
    var atRest: Bool {
        for i in 0..<EdgeMath.columns where raw[i] >= EdgeMath.restLevel || abs(velocity[i]) >= 0.01 { return false }
        return breath < EdgeMath.restLevel
    }

    // The calm still picture for Reduce Motion: even columns, a gentle breath.
    static let still: EdgeState = {
        var s = EdgeState()
        s.raw = [Float](repeating: 0.25, count: EdgeMath.columns)
        s.columns = s.raw
        s.breath = 0.3
        return s
    }()
}

// MARK: the liquid bar: size, motion, auto-level, ceiling, colour

enum EdgeLiquid {
    // How far the peaks may rise above the bar's top edge (points).
    static let headroom: Float = 36
    // Spare room above that for the glow, and below the bar's top edge for the rounded corners (points).
    static let glowMargin: Float = 8
    static let cornerDepth: Float = 14

    // How far below the bar's top edge the outline is at `x` across the bar (0 along the flat top,
    // `radius` at the very end of a capsule). The drawing code uses the same formula.
    static func baseline(x: Float, width: Float, radius: Float) -> Float {
        let dx = min(max(x, 0), max(width, 0))
        let edge = min(dx, width - dx)
        if radius <= 0 || edge >= radius { return 0 }
        let across = radius - edge
        return radius - max(radius * radius - across * across, 0).squareRoot()
    }
}

// The soft ceiling: up to 60% of the headroom the height passes through unchanged; above that it bends
// over smoothly and never reaches more than the headroom, however big the input.
enum EdgeSoftCeiling {
    static let knee: Float = 0.6

    static func apply(_ height: Float, headroom: Float) -> Float {
        if height <= 0 || headroom <= 0 { return 0 }
        let start = headroom * knee
        if height <= start { return height }
        let room = headroom - start
        return min(start + room * (1 - exp(-(height - start) / room)), headroom)
    }
}

// The auto-level: a slow average of how loud the song is, which turns the picture down for loud songs
// and up for quiet ones (never below x0.55 or above x1.5).
enum EdgeAutoLevel {
    static let reference: Float = 0.4
    static let rate: Float = 0.25          // about a four second memory

    static func step(average: Float, loudness: Float, dt: Float) -> Float {
        EdgeMath.follow(average, min(max(loudness, 0), 1), dt: dt, attack: rate, release: rate)
    }

    static func gain(average: Float) -> Float {
        min(max(reference / max(average, 0.05), 0.55), 1.5)
    }
}

// How one column moves. Smooth bounce and Calm are springs (worked out exactly for any step size);
// Punchy simply chases the target quickly.
enum EdgeMotionMath {
    static let settleRate: Float = 5       // how fast the edge eases down when paused

    // Spring settings: omega is how fast it swings (radians a second), zeta how strongly it is damped
    // (1 or more = no overshoot). nil = not a spring.
    static func spring(_ motion: EdgeVizMotion) -> (omega: Float, zeta: Float)? {
        switch motion {
        case .calm: return (6, 1)
        case .smoothBounce: return (15, 0.55)
        case .punchy, .snappy: return nil
        case .liquid: return (3.5, 1)       // slow and thick, never overshoots
        case .flow: return (9, 0.8)         // a gentle swing; the wave travels (see flowTarget)
        case .elastic: return (11, 0.28)    // swings past the mark and wobbles back
        }
    }

    // Flow: each column leans on its neighbour nearer the middle (as it was a moment ago), so a hit in the
    // middle travels outwards as a wave.
    static func flowTarget(own: Float, inner: Float) -> Float { 0.55 * own + 0.45 * inner }

    // Calm follows the mood more than the beat: each column leans 60% towards the average of all columns.
    static func shapeTarget(_ column: Float, mean: Float, motion: EdgeVizMotion) -> Float {
        switch motion {
        case .calm: return 0.4 * column + 0.6 * mean
        case .liquid: return 0.5 * column + 0.5 * mean
        default: return column
        }
    }

    // One step of a column towards `target`. dt (seconds) is clamped to 0...0.1. Never goes below flat.
    static func step(position: Float, velocity: Float, target: Float, dt: Float,
                     motion: EdgeVizMotion) -> (position: Float, velocity: Float) {
        let t = min(max(dt, 0), 0.1)
        guard let s = spring(motion) else {
            // Punchy: quick up, medium down. Snappy: very quick both ways.
            let fast = motion == .snappy
            let p = EdgeMath.follow(position, target, dt: t, attack: fast ? 90 : 45, release: fast ? 30 : 12)
            return (max(p, 0), 0)
        }
        let a = position - target
        let w = s.omega, z = s.zeta
        var p: Float, v: Float
        if z >= 1 {
            let b = velocity + w * a
            let e = exp(-w * t)
            p = target + (a + b * t) * e
            v = (b - w * (a + b * t)) * e
        } else {
            let wd = w * (1 - z * z).squareRoot()
            let c = (velocity + z * w * a) / wd
            let e = exp(-z * w * t)
            let cs = cos(wd * t), sn = sin(wd * t)
            p = target + e * (a * cs + c * sn)
            v = e * ((c * wd - z * w * a) * cs + (-a * wd - z * w * c) * sn)
        }
        if p < 0 { p = 0; v = max(v, 0) }
        return (p, v)
    }
}

// The edge's colours: one at the left end of the bar and one at the right, plus how strongly they tint
// the milky white (0 = pure milky white).
struct EdgePalette: Equatable {
    var left: RGBColor
    var right: RGBColor
    var strength: Double
    // 0 = plain (left to right), 1 = rainbow (hue runs along the bar), 2 = heat (the colour follows the height).
    var mode: Float = 0

    static let milk = EdgePalette(left: RGBColor(r: 1, g: 1, b: 1), right: RGBColor(r: 1, g: 1, b: 1), strength: 0)

    // A neighbouring shade: the hue moves on by 0.07 of the colour wheel, same saturation and brightness.
    static func neighbour(of c: RGBColor) -> RGBColor {
        let hsv = CoverColorMath.toHSV(c)
        var h = hsv.h + 0.07
        if h >= 1 { h -= 1 }
        return CoverColorMath.fromHSV(h: h, s: hsv.s, v: hsv.v)
    }

    // The colours for a colour setting and the song's cover colour (nil while unknown = milky white).
    // `neon` is the picked neon colour (only used by Neon).
    static func make(_ mode: EdgeVizColour, cover: RGBColor?, neon: RGBColor? = nil) -> EdgePalette {
        let white = RGBColor(r: 1, g: 1, b: 1)
        switch mode {
        case .rainbow: return EdgePalette(left: white, right: white, strength: 1, mode: 1)
        case .heat: return EdgePalette(left: white, right: white, strength: 1, mode: 2)
        case .silver:
            return EdgePalette(left: RGBColor(r: 0.70, g: 0.74, b: 0.80), right: RGBColor(r: 0.88, g: 0.90, b: 0.94), strength: 1)
        case .neon:
            let lit = CoverColorMath.towardWhite(neon ?? RGBColor(r: 0, g: 0.9, b: 1), amount: 0.1)
            return EdgePalette(left: lit, right: lit, strength: 1)
        default: break
        }
        guard mode != .milk, let c = cover else { return .milk }
        let lit = CoverColorMath.towardWhite(c, amount: 0.25)
        if mode == .cover { return EdgePalette(left: lit, right: lit, strength: 1) }
        return EdgePalette(left: lit, right: CoverColorMath.towardWhite(neighbour(of: c), amount: 0.25), strength: 1)
    }

    // A straight blend between two palettes, `t` 0 = self, 1 = other.
    func mixed(with other: EdgePalette, _ t: Double) -> EdgePalette {
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        func lerp(_ a: RGBColor, _ b: RGBColor) -> RGBColor { RGBColor(r: lerp(a.r, b.r), g: lerp(a.g, b.g), b: lerp(a.b, b.b)) }
        return EdgePalette(left: lerp(left, other.left), right: lerp(right, other.right), strength: lerp(strength, other.strength),
                           mode: t < 0.5 ? mode : other.mode)
    }
}

// Fades from one palette to the next over 1.5 seconds (a new song, or a changed colour setting).
struct EdgeColourFade: Equatable {
    static let duration: Float = 1.5
    private(set) var from: EdgePalette
    private(set) var to: EdgePalette
    private var elapsed: Float

    init(_ palette: EdgePalette = .milk) { from = palette; to = palette; elapsed = Self.duration }

    var isDone: Bool { elapsed >= Self.duration }
    var current: EdgePalette { isDone ? to : from.mixed(with: to, Double(EdgeVizBlend.smoothstep(elapsed / Self.duration))) }

    // Starts fading to `palette` from whatever is showing now. Asking for the palette already heading there does nothing.
    mutating func setTarget(_ palette: EdgePalette) {
        if palette == to { return }
        from = current
        to = palette
        elapsed = 0
    }

    mutating func advance(by dt: Float) {
        if isDone { return }
        elapsed = min(elapsed + max(dt, 0), Self.duration)
    }

    mutating func finish() { from = to; elapsed = Self.duration }
}

// Made-up music levels for the demo (-FakePlex), so screenshots show the edge moving without real sound:
// a beat twice a second with a slow wobble. Always 0...1.
enum EdgeDemoLevels {
    static func bands(at time: Double) -> [Float] {
        let e = pow(max(0, sin(2 * Double.pi * 2 * time)), 3)
        return (0..<EdgeMath.bands).map { i in
            let v = 0.25 + 0.5 * e * (1 - Double(i) * 0.08) + 0.12 * sin(time * (1.3 + Double(i) * 0.7) + Double(i))
            return Float(min(max(v, 0), 1))
        }
    }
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
