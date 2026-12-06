import Foundation

// Small pure helpers for the full-screen Milk view: when to move to another preset in Shuffle,
// how fast to draw, what to feed the picture when no sound arrives, and what the settings may hold.
// The rules for moving between presets are the desktop player's (glass.rs `auto_mode`).
enum MilkShow {
    // Settings keys and values (Settings > Full-screen visualizer).
    static let presetKey = "milk.preset"
    static let qualityKey = "milk.quality"
    static let changeEveryKey = "milk.changeEvery"
    static let shuffleValue = "shuffle"          // stored in `milk.preset` for Shuffle
    static let changeEveryChoices = [10, 20, 40, 60]
    static let defaultChangeEvery = 20

    // How long the targets are kept after the view left the screen or the app went away (seconds).
    static let releaseDelay: TimeInterval = 30
    // No new levels for this long and the picture is fed the pretend input.
    static let staleAfter: TimeInterval = 0.5

    // 60 frames a second; 30 in Low Power Mode or when the phone is getting hot.
    static func framesPerSecond(lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Int {
        if lowPower { return 30 }
        switch thermal {
        case .serious, .critical: return 30
        default: return 60
        }
    }

    // A saved "change every" value that is not one of the choices becomes the default.
    static func cleanChangeEvery(_ seconds: Int) -> Int {
        changeEveryChoices.contains(seconds) ? seconds : defaultChangeEvery
    }

    // Which preset a saved name means: nil for Shuffle, an unknown name or an empty list.
    static func fixedPreset(saved: String, names: [String]) -> Int? {
        if saved == shuffleValue { return nil }
        return names.firstIndex(of: saved)
    }

    // The previous / next preset, wrapping round. With no presets it stays on 0.
    static func neighbour(of index: Int, step: Int, count: Int) -> Int {
        if count <= 0 { return 0 }
        return ((index + step) % count + count) % count
    }

    // Something like music, for when nothing arrives (the desktop's pretend input, glass.rs). `clock` is seconds.
    static func pretend(clock t: Float) -> MilkInput {
        var input = MilkInput()
        let beat = (t * 2).truncatingRemainder(dividingBy: 1)
        for n in 0..<MilkInput.waveLength {
            let x = Float(n)
            input.left[n] = 0.35 * sin(x * 0.07 + t * 9) + 0.2 * sin(x * 0.23 + t * 3) * exp(-beat * 3)
            input.right[n] = 0.35 * cos(x * 0.05 - t * 7) + 0.2 * sin(x * 0.31 - t * 2) * exp(-beat * 3)
        }
        input.energies = SIMD3<Float>(0.02 + 0.3 * exp(-beat * 7),
                                      0.05 + 0.02 * abs(sin(t * 3)),
                                      0.02 + 0.015 * abs(sin(t * 7)))
        // Band levels as the desktop's pretend music makes them (its phase runs at 4 per second here, so
        // the swell lands on the same beat as the energies).
        let phase = t * 4
        let swell = exp(-((phase * 0.5).truncatingRemainder(dividingBy: 1)) * 5)
        for band in 0..<8 {
            let b = Float(band)
            input.bands[band] = min(1, 0.28 + 0.3 * swell * (1 - b / 8) + 0.1 * abs(sin(phase * (0.3 + b * 0.2))))
        }
        return input
    }
}

// Spots a beat in the low end: a jump above its own slow average (after the desktop's `music_now`).
struct MilkBeat {
    private var slow: Float = 0
    private var wait: Float = 0

    // `low` is the low-band energy. Returns true on the frame a beat starts (at most every quarter second).
    mutating func hear(low: Float, dt: Float) -> Bool {
        slow += (low - slow) * (1 - exp(-3 * dt))
        wait = max(wait - dt, 0)
        if low > slow * 1.15 + 0.02 && wait <= 0 {
            wait = 0.25
            return true
        }
        return false
    }
}

// Shuffle: stays on one preset for `hold` seconds, then moves on at the next beat (or after half as long
// again if no beat comes), to a random preset other than the one showing.
struct MilkShuffle {
    private var seed: UInt32
    private(set) var held: Float = 0

    init(seed: UInt32 = 0x9E37_79B9) { self.seed = max(seed, 1) }

    // Starts a full stay again (a manual change, or Shuffle just switched on).
    mutating func restart() { held = 0 }

    // Time moves on by `dt`. Returns the preset to change to, or nil to stay.
    mutating func advance(dt: Float, hold: Float, beat: Bool, count: Int, current: Int) -> Int? {
        held += dt
        let stay = max(hold, 2)
        if count < 2 { return nil }
        guard held >= stay, beat || held >= stay * 1.5 else { return nil }
        held = 0
        return pick(count: count, except: current)
    }

    // A random preset from `pool` other than `current`; `current` itself only when the pool holds nothing
    // else; 0 for an empty pool. Used for Shuffle favourites (MilkFavourites.shufflePool).
    mutating func pick(from pool: [Int], except current: Int) -> Int {
        let others = pool.filter { $0 != current }
        if others.isEmpty { return pool.first ?? 0 }
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return others[Int(seed % UInt32(others.count))]
    }

    // A random preset other than `current` (a small xorshift, as the desktop's `random_kind_except`).
    mutating func pick(count: Int, except current: Int) -> Int {
        if count < 2 { return 0 }
        while true {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            let choice = Int(seed % UInt32(count))
            if choice != current { return choice }
        }
    }
}
