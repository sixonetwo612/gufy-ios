import Foundation

// The second round of the mini player edge: beats, kick glow, sparks, the voice line, the middle
// layout, the colour wipe and AutoMix sweep, height and bar look. All plain maths, so it can be unit
// tested (Tests/EdgeViz2Tests.swift). No UIKit or SwiftUI in here.

// MARK: settings pieces

// How tall the edge may rise: Small, Medium (the original) or Tall.
enum EdgeHeight: String, Codable, CaseIterable, Equatable {
    case small, medium, tall

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .tall: return "Tall"
        }
    }

    // How far the peaks may rise above the bar (points). Medium is what the edge always had.
    var headroom: Float {
        switch self {
        case .small: return 24
        case .medium: return EdgeLiquid.headroom
        case .tall: return 52
        }
    }
}

// The look of the mini player bar itself: the frosted glass it always had, or pure black for OLED screens.
enum EdgeBarLook: String, Codable, CaseIterable, Equatable {
    case frosted, black

    var displayName: String {
        switch self {
        case .frosted: return "Frosted"
        case .black: return "Black"
        }
    }
}

// Colours stored as "#RRGGBB" text in the settings.
enum EdgeHex {
    static let defaultNeon = "#00E5FF"

    // "#RRGGBB" (the # is optional, upper or lower case) -> a colour; anything else -> nil.
    static func parse(_ text: String) -> RGBColor? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let value = UInt32(t, radix: 16) else { return nil }
        return RGBColor(r: Double((value >> 16) & 0xFF) / 255,
                        g: Double((value >> 8) & 0xFF) / 255,
                        b: Double(value & 0xFF) / 255)
    }

    // A colour -> "#RRGGBB" (each part rounded to a whole 0...255 and kept in range).
    static func string(_ c: RGBColor) -> String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }
}

// MARK: the middle layout

enum EdgeLayout {
    // Where along the edge (s: 0 = left end, 1 = right end) which band shows: |s - 0.5| * 2 runs from 0 in
    // the middle (bass) to 1 at both ends (treble).
    static func distanceFromMiddle(_ s: Float) -> Float { min(abs(s - 0.5) * 2, 1) }

    // The same as a band position 0...7 (fractions mean "between two bands").
    static func bandPosition(_ s: Float) -> Float { distanceFromMiddle(s) * Float(EdgeMath.bands - 1) }

    // The 8 band levels spread over `columns` columns, bass in the middle, mirrored, treble at both ends.
    static func spreadMiddle(_ bands: [Float], columns: Int) -> [Float] {
        if columns <= 0 { return [] }
        let last = EdgeMath.bands - 1
        var result = [Float]()
        result.reserveCapacity(columns)
        for i in 0..<columns {
            let p = bandPosition((Float(i) + 0.5) / Float(columns))
            let k = min(Int(p.rounded(.down)), last - 1)
            let f = p - Float(k)
            result.append(bands[k] + (bands[k + 1] - bands[k]) * f)
        }
        return result
    }

    // The column one step nearer the middle (the middle columns lean on themselves).
    static func innerColumn(of i: Int, columns: Int) -> Int {
        let half = columns / 2
        if i < half - 1 { return i + 1 }
        if i > half { return i - 1 }
        return i
    }

    // How strongly the beat bounce lifts a column: 1.0 in the middle, 0.5 at the ends.
    static func pulseWeight(column i: Int, columns: Int) -> Float {
        1 - 0.5 * distanceFromMiddle((Float(i) + 0.5) / Float(columns))
    }

    // How strongly the voice line stands: a gentle swell over the middle, so it reads as a line, not a bar.
    static func voiceWeight(column i: Int, columns: Int, phase: Float) -> Float {
        let s = (Float(i) + 0.5) / Float(columns)
        return 0.75 + 0.25 * sin(2 * Float.pi * (s * 1.5 - phase * 2))
    }
}

// MARK: kicks, beats, sparks

// Spots a kick drum in the low end: the bass level jumps well above its own slow average while rising.
// (Same idea as MilkBeat, tuned for the 0...1 decibel levels of the 8-band meter.)
struct EdgeKickDetector: Equatable {
    static let jump: Float = 0.07
    static let wait: Float = 0.2          // seconds between two kicks at the very least
    private(set) var slow: Float = 0
    private(set) var previous: Float = 0
    private var cooldown: Float = 0

    // The bass level for the kick: the louder of the two lowest bands.
    static func bass(_ bands: [Float]) -> Float { bands.count >= 2 ? max(bands[0], bands[1]) : (bands.first ?? 0) }

    // `bass` is the current bass level, `dt` seconds since the last call. True on the frame a kick starts.
    mutating func hear(bass: Float, dt: Float) -> Bool {
        let step = min(max(dt, 0), 0.1)
        cooldown = max(cooldown - step, 0)
        let isKick = bass > previous && bass > slow + Self.jump && cooldown <= 0
        slow += (bass - slow) * (1 - exp(-3 * step))
        previous = bass
        if isKick { cooldown = Self.wait }
        return isKick
    }

    mutating func reset() { self = EdgeKickDetector() }
}

// Decides when the beat bounce fires. Times are plain seconds on any steady clock.
//  - No steady tempo known: the bounce fires on every detected kick (at most every 0.15 s).
//  - Steady tempo known: the bounce fires at the PREDICTED beat time. Each kick that lands close to a
//    predicted beat nudges the beats half of the way to it (phase lock); kicks far from the grid are
//    ignored. After 8 seconds without a close kick the lock is let go until the next kick.
struct EdgeBeatClock: Equatable {
    static let minGap = 0.15
    static let lockWindow = 0.25          // a kick counts when within 25% of a beat from a predicted beat
    static let giveUp = 8.0
    static let steadyNeeded = 0.6
    static let bpmRange: ClosedRange<Double> = 60...200

    private(set) var period: Double?
    private(set) var nextBeat: Double?
    private var lastLock = -1000.0
    private var lastFire = -1000.0

    // The song's tempo from its song map. Not steady (or no tempo, or an odd bpm): reactive mode.
    mutating func setTempo(bpm: Double?, steady: Double?) {
        let before = period
        if let bpm = bpm, let steady = steady, bpm.isFinite, steady >= Self.steadyNeeded, Self.bpmRange.contains(bpm) {
            period = 60 / bpm
        } else {
            period = nil
        }
        if period != before { nextBeat = nil }
    }

    // A new song or a seek: forget the lock (the tempo stays).
    mutating func reset() {
        nextBeat = nil
        lastLock = -1000
        lastFire = -1000
    }

    // Call once per frame. `kick` = a kick was heard this frame. True = bounce now.
    mutating func advance(now: Double, kick: Bool) -> Bool {
        guard let p = period else {
            if kick && now - lastFire >= Self.minGap {
                lastFire = now
                return true
            }
            return false
        }
        var fire = false
        if kick {
            if let next = nextBeat {
                var err = now - next
                err -= p * (err / p).rounded()          // into -p/2 ... p/2
                if abs(err) <= Self.lockWindow * p {
                    nextBeat = next + err * 0.5
                    lastLock = now
                }
            } else {
                // First kick: the beats start here, and this kick is itself the first bounce.
                nextBeat = now + p
                lastLock = now
                if now - lastFire >= Self.minGap { fire = true; lastFire = now }
            }
        }
        if let next = nextBeat {
            if now - lastLock > Self.giveUp {
                nextBeat = nil
            } else if now >= next {
                let skipped = ((now - next) / p).rounded(.down) + 1
                nextBeat = next + skipped * p
                if now - lastFire >= Self.minGap { fire = true; lastFire = now }
            }
        }
        return fire
    }
}

// When a spark may be born: bass and overall energy together are well above their running average, and
// the last spark is at least 2 seconds old.
struct EdgeSparkRule: Equatable {
    static let minGap: Float = 2
    static let averageRate: Float = 0.4       // about a 2.5 second memory

    private(set) var average: Float = 0
    private(set) var sinceLast: Float = 0     // starts at 0: the first spark comes after 2 seconds at the earliest

    static func energy(bass: Float, overall: Float) -> Float { 0.5 * bass + 0.5 * overall }

    // True when a spark should be born now.
    mutating func hear(bass: Float, overall: Float, dt: Float) -> Bool {
        let step = min(max(dt, 0), 0.1)
        sinceLast += step
        let e = Self.energy(bass: bass, overall: overall)
        let big = e > average * 1.3 + 0.05
        average += (e - average) * (1 - exp(-Self.averageRate * step))
        if big && sinceLast >= Self.minGap {
            sinceLast = 0
            return true
        }
        return false
    }
}

// Ten spark slots, made once and reused (nothing is allocated while playing). A spark floats up from the
// line and fades.
struct EdgeSparks: Equatable {
    static let slots = 10

    struct Spark: Equatable {
        var x: Float = 0          // 0...1 across the bar
        var y0: Float = 0         // starting height above the bar's top edge (points)
        var speed: Float = 0      // points a second
        var life: Float = 1       // seconds
        var age: Float = 0
        var active = false
    }

    private(set) var items = [Spark](repeating: Spark(), count: slots)
    private var seed: UInt32 = 0x2545_F491

    // A small repeatable random number, 0..<1.
    private mutating func random() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(seed & 0xFFFFFF) / Float(0x1000000)
    }

    // Height above the bar after `age` seconds: it starts quick and slows a little.
    static func height(of s: Spark) -> Float { s.y0 + s.speed * s.age * (1 - 0.3 * s.age / max(s.life, 0.01)) }

    // Brightness 0...1: fades in over the first 0.08 s, fades out over its life, and dims near `limit` (the
    // top of the layer) so a spark never gets cut off.
    static func alpha(of s: Spark, limit: Float) -> Float {
        guard s.active else { return 0 }
        let t = min(max(s.age / max(s.life, 0.01), 0), 1)
        let fadeIn = min(s.age / 0.08, 1)
        let y = height(of: s)
        let top = EdgeSparks.smoothstep(limit, limit - 8, y)
        return pow(1 - t, 1.5) * fadeIn * top
    }

    // Like Metal's smoothstep (works when edge0 > edge1 too).
    static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // Starts a spark where the line is (`lineAt` gives the line's height in points for an x of 0...1).
    // Takes a free slot, else the oldest.
    mutating func spawn(_ columnAt: (Float) -> Float) {
        let x = 0.15 + 0.7 * random()
        var slot = 0
        var best: Float = -1
        for i in 0..<Self.slots {
            if !items[i].active { slot = i; best = .infinity; break }
            if items[i].age > best { best = items[i].age; slot = i }
        }
        items[slot] = Spark(x: x, y0: columnAt(x), speed: 22 + 14 * random(), life: 1.0 + 0.5 * random(), age: 0, active: true)
    }

    mutating func step(dt: Float) {
        let t = min(max(dt, 0), 0.1)
        for i in 0..<Self.slots where items[i].active {
            items[i].age += t
            if items[i].age >= items[i].life { items[i].active = false }
        }
    }

    var anyActive: Bool { items.contains { $0.active } }

    // x, height, brightness for every slot, in a flat list of 30 numbers for the drawing code.
    func packed(limit: Float) -> [Float] {
        var out = [Float]()
        out.reserveCapacity(Self.slots * 3)
        for s in items {
            out.append(s.x)
            out.append(Self.height(of: s))
            out.append(Self.alpha(of: s, limit: limit))
        }
        return out
    }
}

// Where the singing is, for the voice line.
enum EdgeVoiceCue: Equatable {
    case unknown      // no song map: the line is on, but faint
    case singing
    case quiet        // a song map says nobody sings here: the line is hidden

    // How visible the line should be: 0 hidden ... 1 full.
    var gateTarget: Float {
        switch self {
        case .unknown: return 0.35
        case .singing: return 1
        case .quiet: return 0
        }
    }

    static func cue(map: SongMap?, seconds: Double) -> EdgeVoiceCue {
        guard let map = map, map.singing != nil else { return .unknown }
        return map.isSinging(at: seconds) ? .singing : .quiet
    }
}

// Which extras are on.
struct EdgeExtrasOptions: Equatable {
    var beatSync = true
    var kickGlow = true
    var sparks = true
    var voiceLine = true
}

// Everything the second round adds, stepped once a frame: the kick glow, the beat bounce, the sparks and
// the voice line.
struct EdgeExtras: Equatable {
    static let glowDecay: Float = 8.5      // per second: the glow is down to about 5% after 0.35 s
    static let pulseDecay: Float = 9       // the bounce lift fades in about a third of a second
    static let voiceColumns = 24

    var detector = EdgeKickDetector()
    var clock = EdgeBeatClock()
    var rule = EdgeSparkRule()
    var sparks = EdgeSparks()
    private(set) var pulse: Float = 0
    private(set) var glow: Float = 0
    private(set) var voice = [Float](repeating: 0, count: voiceColumns)
    private(set) var voiceGate: Float = 0

    // The voice level: the mean of the 800, 1800 and 4000 Hz bands.
    static func voiceLevel(_ bands: [Float]) -> Float {
        guard bands.count >= 6 else { return 0 }
        return (bands[3] + bands[4] + bands[5]) / 3
    }

    // `columns`: the main line's columns (for where a spark starts). `reach`: points a full column rises.
    mutating func step(bands: [Float], playing: Bool, dt: Float, now: Double, phase: Float, intensity: Float,
                       options: EdgeExtrasOptions, cue: EdgeVoiceCue, columns: [Float], reach: Float) {
        let step = min(max(dt, 0), 0.1)
        if playing {
            let kick = detector.hear(bass: EdgeKickDetector.bass(bands), dt: step)
            if kick && options.kickGlow { glow = 1 }
            if clock.advance(now: now, kick: kick) && options.beatSync { pulse = 1 }
            let overall = EdgeMath.loudness(bands)
            if rule.hear(bass: EdgeKickDetector.bass(bands), overall: overall, dt: step) && options.sparks {
                sparks.spawn { x in
                    let i = min(max(Int(x * Float(EdgeMath.columns)), 0), EdgeMath.columns - 1)
                    return columns.indices.contains(i) ? columns[i] * reach : 0
                }
            }
        } else {
            detector.reset()
            clock.reset()
        }
        if !options.beatSync { pulse = 0 }
        if !options.kickGlow { glow = 0 }
        pulse *= exp(-Self.pulseDecay * step)
        glow *= exp(-Self.glowDecay * step)
        if pulse < 0.002 { pulse = 0 }
        if glow < 0.002 { glow = 0 }
        sparks.step(dt: step)

        // The voice line: the mid bands, gently waved along the bar, faded in and out by the cue.
        let level = playing && options.voiceLine ? EdgeMath.shape(Self.voiceLevel(bands), intensity: intensity) : 0
        let gateWanted: Float = playing && options.voiceLine ? cue.gateTarget : 0
        voiceGate = EdgeMath.follow(voiceGate, gateWanted, dt: step, attack: 4, release: 4)
        for i in 0..<Self.voiceColumns {
            let target = level * EdgeLayout.voiceWeight(column: i, columns: Self.voiceColumns, phase: phase)
            voice[i] = EdgeMath.follow(voice[i], target, dt: step, attack: 14, release: 6)
        }
    }

    // Everything back to still at once (Reduce Motion).
    mutating func calm() {
        pulse = 0
        glow = 0
        voiceGate = 0
        for i in 0..<voice.count { voice[i] = 0 }
        sparks = EdgeSparks()
    }

    // Nothing is moving: the drawing may stop asking for frames.
    var atRest: Bool {
        pulse == 0 && glow == 0 && !sparks.anyActive && voiceGate < 0.01 && voice.allSatisfy { $0 < EdgeMath.restLevel }
    }
}

// MARK: colour wipe and AutoMix sweep

// An AutoMix blend that is playing now: when its item started and how long the blend lasts. The edge works
// out how far along it is from the clock each frame. `incomingKey` is the song coming in (the colour the
// sweep brings is that song's cover colour, which the edge already reads for the current song).
struct EdgeBlendWindow: Equatable {
    var start: Date
    var duration: Double
    var incomingKey: String

    // 0 at the start, 1 at the end (and beyond).
    func progress(at now: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(max(now.timeIntervalSince(start) / duration, 0), 1)
    }

    // Still worth drawing: not yet finished.
    func isRunning(at now: Date) -> Bool { progress(at: now) < 1 }
}

// A colour change that moves across the bar instead of fading:
//  - wipe: the new colour runs in from the left end to the right end (a new song, 0.9 s).
//  - sweep: during an AutoMix blend the new colour comes in softly from the right while the old one holds
//    the left, meeting further left as the blend goes on, until the new colour has the whole bar.
struct EdgeColourWipe: Equatable {
    static let wipeSeconds = 0.9
    static let softness: Float = 0.12     // how wide the soft edge is, as a part of the bar's width

    enum Direction: Float { case none = 0, wipe = 1, sweep = -1 }

    private(set) var from = EdgePalette.milk
    private(set) var to = EdgePalette.milk
    private(set) var direction = Direction.none
    private(set) var begin = 0.0
    private(set) var duration = EdgeColourWipe.wipeSeconds

    // Starts a new-song wipe at time `now` (seconds).
    mutating func startWipe(from: EdgePalette, to: EdgePalette, now: Double) {
        self.from = from; self.to = to
        direction = .wipe; begin = now; duration = Self.wipeSeconds
    }

    // Starts a sweep that runs from `begin` for `duration` seconds.
    mutating func startSweep(from: EdgePalette, to: EdgePalette, begin: Double, duration: Double) {
        self.from = from; self.to = to
        direction = .sweep; self.begin = begin; self.duration = max(duration, 0.1)
    }

    // The colour the incoming song gets changed (the cover arrived late): only the new colour changes.
    mutating func retarget(_ palette: EdgePalette) { to = palette }

    mutating func stop() { direction = .none }

    func progress(now: Double) -> Float {
        guard direction != .none else { return 1 }
        return Float(min(max((now - begin) / duration, 0), 1))
    }

    func isActive(now: Double) -> Bool { direction != .none && progress(now: now) < 1 }

    // Where the soft edge is, as a part of the bar's width measured from the side the new colour comes from:
    // -softness at the start, 1 + softness at the end, with an ease in and out.
    func front(now: Double) -> Float {
        let e = EdgeVizBlend.smoothstep(progress(now: now))
        return -Self.softness + (1 + 2 * Self.softness) * e
    }

    // How much of the new colour shows at x (0 = left end ... 1 = right end): 0...1.
    func weight(at x: Float, now: Double) -> Float {
        switch direction {
        case .none: return 1
        case .wipe: return 1 - EdgeSparks.smoothstep(front(now: now) - Self.softness, front(now: now), x)
        case .sweep:
            let mirrored = 1 - x
            return 1 - EdgeSparks.smoothstep(front(now: now) - Self.softness, front(now: now), mirrored)
        }
    }
}
