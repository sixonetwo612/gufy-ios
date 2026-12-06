import Foundation

// "Mix in 0:12" in the Dynamic Island and on the lock screen: when will the lined-up blend start?
// Pure maths so it is easy to test. The player calls it only when something changes (blend lined up,
// pause or resume, seek, speed change, drop, start), never every second: the system counts down by itself.
enum MixCountdown {
    // The wall-clock moment the blend joins.
    //   join     - where in the song the blend takes over (song seconds)
    //   position - where the playhead is now (song seconds)
    //   speed    - playback speed (1 = normal; wall-clock seconds are song seconds divided by it)
    // nil when the join is already behind the playhead or the speed is not above 0.
    static func mixAt(join: Double, position: Double, speed: Double, now: Date) -> Date? {
        guard speed > 0, join > position else { return nil }
        return now.addingTimeInterval((join - position) / speed)
    }
}
