import Foundation

// Small pure helpers for the screensaver timer and the demo launch arguments.
enum ScreensaverTiming {
    // Seconds of quiet needed before the screensaver shows. The demo can shorten it (`-ScreensaverAfterSeconds 3`).
    static func afterSeconds(minutes: Int, demoOverride: Double?) -> Double {
        if let demoOverride { return demoOverride }
        return Double(Screensaver.cleanAfter(minutes) * 60)
    }

    // How long to wait from now until the screensaver is due (never negative).
    static func secondsUntilDue(afterSeconds: Double, idleSeconds: Double) -> Double {
        max(0, afterSeconds - idleSeconds)
    }

    // The contract's rule, except that the demo may use its own number of seconds.
    static func shouldShow(on: Bool, onlyCharging: Bool, charging: Bool, playing: Bool,
                           idleSeconds: Double, afterMinutes: Int, demoOverride: Double?) -> Bool {
        if let demoOverride {
            return Screensaver.keepAwake(on: on, onlyCharging: onlyCharging, charging: charging, playing: playing)
                && idleSeconds >= demoOverride
        }
        return Screensaver.shouldShow(on: on, onlyCharging: onlyCharging, charging: charging, playing: playing,
                                      idleSeconds: idleSeconds, afterMinutes: afterMinutes)
    }

    // `-ScreensaverAfterSeconds <n>`: only in the -FakePlex demo, only a positive number.
    static func demoAfterSeconds(arguments: [String]) -> Double? {
        guard arguments.contains("-FakePlex"),
              let at = arguments.firstIndex(of: "-ScreensaverAfterSeconds"),
              at + 1 < arguments.count,
              let seconds = Double(arguments[at + 1]), seconds > 0 else { return nil }
        return seconds
    }

    // `-PretendCharging`: only in the -FakePlex demo.
    static func demoPretendsCharging(arguments: [String]) -> Bool {
        arguments.contains("-FakePlex") && arguments.contains("-PretendCharging")
    }
}
