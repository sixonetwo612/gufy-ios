import Foundation

// When "Feel the beat" may run, and how often it may tap.
enum BeatTapRule {
    // The phone never taps twice within this many seconds, whatever the detector says.
    static let minGap = 0.25

    // Runs only when it is switched on, music plays, the app is in front,
    // Low Power Mode is off and the sound is not going over AirPlay (it would arrive late).
    static func shouldRun(on: Bool, playing: Bool, inFront: Bool, lowPower: Bool, airPlay: Bool) -> Bool {
        on && playing && inFront && !lowPower && !airPlay
    }

    // `last` is the time of the previous tap (nil if none yet), both in seconds on a steady clock.
    static func mayTap(now: Double, last: Double?) -> Bool {
        guard let last = last else { return true }
        return now - last >= minGap
    }
}
