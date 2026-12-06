import Foundation

// Slowed and sped-up modes (phase 12 batch 4). The whole app plays at one speed, kept across launches.
// By default the pitch follows the speed, like a record played slower or faster ("slowed" and "sped up" edits);
// "Keep pitch" changes only the tempo.
//
// Rules that must always hold:
// - All song times (boundary marks, AutoMix and gapless lead times, blend splice times, shown progress) stay in
//   SONG time. Only waits measured on the wall clock (host time) are divided by the speed.
// - Both players (the main one and the hand-over spare) always play at the chosen speed; the spare is started
//   with setRate(speed, time:, atHostTime:), never 1.0.
// - Now Playing info (lock screen) carries the speed as PlaybackRate while playing (0 while paused) and as
//   DefaultPlaybackRate, so the lock screen clock moves at the right pace.
enum PlaybackSpeed {
    static let key = "playback.speed"            // Double; nothing stored = 1.0
    static let keepPitchKey = "playback.keepPitch"  // Bool; nothing stored = false (pitch follows speed)
    static let normal = 1.0
    static let choices: [Double] = [0.8, 0.85, 0.9, 1.0, 1.1, 1.15, 1.25]

    // The stored speed if it is one of `choices`, else 1.0.
    static func chosen(_ defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.double(forKey: key)
        return choices.contains(stored) ? stored : normal
    }

    static func keepsPitch(_ defaults: UserDefaults = .standard) -> Bool {
        return defaults.bool(forKey: keepPitchKey)
    }

    // "1×", "0.8×", "0.85×", "1.25×": the number with no trailing zeros.
    static func shortLabel(_ speed: Double) -> String {
        var text = String(format: "%.2f", speed)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text + "×"
    }

    // "Normal", "Slowed 0.8×", "Sped up 1.25×".
    static func label(_ speed: Double) -> String {
        if abs(speed - normal) < 0.001 { return "Normal" }
        return (speed < normal ? "Slowed " : "Sped up ") + shortLabel(speed)
    }

    // Wall-clock seconds for `songSeconds` of song at `speed` (speed <= 0 is treated as 1).
    // Example: (10, 0.8) -> 12.5. (10, 1.25) -> 8.
    static func wallSeconds(_ songSeconds: Double, speed: Double) -> Double {
        return songSeconds / (speed > 0 ? speed : normal)
    }
}
