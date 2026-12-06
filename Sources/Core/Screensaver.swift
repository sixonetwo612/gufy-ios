import Foundation

// Screensaver mode: while music plays and nobody touches the phone for a while, Gufy fills the screen
// with the full-screen visualizer (a tap brings the app back). To get there before the phone locks
// itself, Gufy keeps the screen awake while `keepAwake` holds. Only while charging by default, to
// spare the battery. Pure rules; the app reads the touches, battery state and playing state.
enum Screensaver {
    static let onKey = "screensaver.on"                  // Bool, default true
    static let onlyChargingKey = "screensaver.onlyCharging" // Bool, default true
    static let afterKey = "screensaver.afterMinutes"     // Int, one of afterChoices
    static let afterChoices = [1, 2, 5, 10]
    static let defaultAfter = 2

    // A saved minutes value that is not a choice becomes the default.
    static func cleanAfter(_ minutes: Int) -> Int { afterChoices.contains(minutes) ? minutes : defaultAfter }

    // Whether the screen should be kept from locking: on, playing, and charging (unless that is not asked for).
    static func keepAwake(on: Bool, onlyCharging: Bool, charging: Bool, playing: Bool) -> Bool {
        on && playing && (charging || !onlyCharging)
    }

    // Whether to show the screensaver now: keepAwake holds and nothing touched the screen for
    // `afterMinutes` (cleaned) minutes. Example: on, charging, playing, 2 min: idle 119 s -> false, 120 s -> true.
    static func shouldShow(on: Bool, onlyCharging: Bool, charging: Bool, playing: Bool,
                           idleSeconds: Double, afterMinutes: Int) -> Bool {
        keepAwake(on: on, onlyCharging: onlyCharging, charging: charging, playing: playing)
            && idleSeconds >= Double(cleanAfter(afterMinutes) * 60)
    }
}
