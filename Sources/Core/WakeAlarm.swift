import Foundation

// The wake-up alarm (phase 5b part C): the plain data and the pure helpers.
// The alarm itself is rung by the system (AlarmKit, iOS 26+), so nothing here runs on a
// timer or in the background. Gufy only saves the alarms, makes the sound clip once when
// an alarm is saved, and starts the music when the person taps Stop.

// What an alarm plays.
enum WakeSource: Codable, Hashable {
    case topMix                  // the first "Made for you" mix on the day it rings
    case mix(id: String)         // one mix, by its id (e.g. "onrepeat")
    case playlist(id: String)    // a Plex playlist, by its rating key
    case shuffleAll              // the whole library, shuffled
}

struct WakeAlarm: Codable, Hashable, Identifiable {
    var id: UUID
    var hour: Int                // 0...23
    var minute: Int              // 0...59
    // Calendar weekday numbers: 1 = Sunday, 2 = Monday ... 7 = Saturday. Sorted, no repeats.
    // Empty means the alarm rings once, at the next matching time.
    var weekdays: [Int]
    var source: WakeSource
    var sourceName: String       // shown in the list, e.g. "On repeat" (saved so no library is needed)
    var snooze: Bool             // a Snooze button that rings again after `WakeAlarmRules.snoozeMinutes`
    var keepPlaying: Bool        // after Stop, the music goes on in Gufy
    var isOn: Bool
    var soundFile: String?       // the clip's file name in Library/Sounds; nil = the standard alarm sound
}

enum WakeAlarmRules {
    static let maxAlarms = 6
    static let snoozeMinutes = 9
    static let clipSeconds = 28.0          // alarm sounds must stay under 30 seconds
    static let fadeInSeconds = 4.0
    static let fadeInFrom: Float = 0.2     // the clip starts at 20 % loudness, so it is heard at once
    static let fadeOutSeconds = 1.5

    // Monday first, as the day buttons are shown: [2, 3, 4, 5, 6, 7, 1].
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    // A new alarm: 7:00 on weekdays, playing the top mix, snooze on, music keeps playing after Stop.
    static func newAlarm(id: UUID = UUID()) -> WakeAlarm {
        WakeAlarm(id: id, hour: 7, minute: 0, weekdays: [2, 3, 4, 5, 6], source: .topMix,
                  sourceName: "My top mix", snooze: true, keepPlaying: true, isOn: true, soundFile: nil)
    }

    // The sound clip's file name for an alarm: "gufy-wake-<UUID>.caf".
    static func soundFileName(for id: UUID) -> String {
        "gufy-wake-\(id.uuidString).caf"
    }
}

enum WakeAlarmText {
    // The repeat line under an alarm's time.
    //   []                     -> "Once"
    //   [1, 2, 3, 4, 5, 6, 7]  -> "Every day"
    //   [2, 3, 4, 5, 6]        -> "Weekdays"
    //   [1, 7]                 -> "Weekends"
    //   [2, 4, 6]              -> "Mon, Wed, Fri"
    //   [1, 2]                 -> "Mon, Sun"        (always Monday first)
    //   [7, 3, 3]              -> "Tue, Sat"        (unsorted input and repeats are fine)
    // Short names: Mon Tue Wed Thu Fri Sat Sun.
    static func repeatText(_ weekdays: [Int]) -> String {
        // Keep only real weekday numbers, without repeats.
        let days = Set(weekdays.filter { (1...7).contains($0) })
        if days.isEmpty { return "Once" }
        if days.count == 7 { return "Every day" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        let names = [1: "Sun", 2: "Mon", 3: "Tue", 4: "Wed", 5: "Thu", 6: "Fri", 7: "Sat"]
        // Monday first, as in the day buttons.
        return WakeAlarmRules.weekdayOrder.filter { days.contains($0) }
            .compactMap { names[$0] }.joined(separator: ", ")
    }

    // One letter per day button, in `WakeAlarmRules.weekdayOrder`: 2 -> "M", 3 -> "T", 4 -> "W",
    // 5 -> "T", 6 -> "F", 7 -> "S", 1 -> "S". Anything else -> "".
    static func dayLetter(_ weekday: Int) -> String {
        switch weekday {
        case 2: return "M"
        case 3, 5: return "T"
        case 4: return "W"
        case 6: return "F"
        case 7, 1: return "S"
        default: return ""
        }
    }

    // How long until the alarm rings, shown under the list.
    // Minutes are rounded UP; days are whole days rounded down.
    //   30 seconds        -> "Rings in 1 min"
    //   45 minutes        -> "Rings in 45 min"
    //   7 h exactly       -> "Rings in 7 h"
    //   7 h 4 min 10 s    -> "Rings in 7 h 5 min"
    //   23 h 59 min 30 s  -> "Rings in 24 h"
    //   24 h exactly      -> "Rings in 1 day"
    //   3 days 5 h        -> "Rings in 3 days"
    //   0 or less         -> "Rings now"
    static func untilText(from now: Date, to ring: Date) -> String {
        let seconds = ring.timeIntervalSince(now)
        if seconds <= 0 { return "Rings now" }
        // A day or more: whole days, rounded down (decided on the raw seconds).
        if seconds >= 24 * 3600 {
            let days = Int(seconds / 86400)
            return days == 1 ? "Rings in 1 day" : "Rings in \(days) days"
        }
        // Less than a day: minutes rounded up.
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "Rings in \(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "Rings in \(hours) h" : "Rings in \(hours) h \(rest) min"
    }
}

enum WakeAlarmMath {
    // The first moment strictly after `now` at hour:minute (second 0) on one of `weekdays`
    // (any day when empty), in `calendar`'s time zone. Uses the calendar's own rules, so a
    // daylight-saving jump still gives the right wall-clock time (or the next valid one).
    // Examples, Gregorian calendar in UTC, now = Tuesday 2026-12-01 06:00:00:
    //   7:00, []      -> 2026-12-01 07:00
    //   6:00, []      -> 2026-12-02 06:00   (the same minute counts as passed)
    //   7:00, [2]     -> 2026-12-07 07:00   (next Monday)
    //   5:00, [3]     -> 2026-12-08 05:00   (Tuesday, but today's has passed)
    //   23:30, [3, 4] -> 2026-12-01 23:30
    static func nextRing(after now: Date, hour: Int, minute: Int, weekdays: [Int],
                         calendar: Calendar) -> Date {
        let days = Set(weekdays.filter { (1...7).contains($0) })
        var base = DateComponents()
        base.hour = hour
        base.minute = minute
        base.second = 0
        // No weekdays: any day. Otherwise ask the calendar once per weekday.
        var candidates: [DateComponents] = [base]
        if !days.isEmpty {
            candidates = days.map { day in
                var parts = base
                parts.weekday = day
                return parts
            }
        }
        let found = candidates.compactMap {
            calendar.nextDate(after: now, matching: $0, matchingPolicy: .nextTime)
        }
        // The earliest one wins. (Falls back to `now` only if the calendar finds nothing.)
        return found.min() ?? now
    }

    // The soonest ring among the alarms that are on, or nil when none is on.
    static func nextRing(of alarms: [WakeAlarm], after now: Date, calendar: Calendar) -> Date? {
        // Only alarms that are switched on count.
        return alarms.filter { $0.isOn }
            .map { nextRing(after: now, hour: $0.hour, minute: $0.minute,
                            weekdays: $0.weekdays, calendar: calendar) }
            .min()
    }

    // Where the clip starts in a song of this length (seconds): past the quiet intro.
    //   >= 90 s -> 30;   40 ..< 90 s -> 10;   shorter (or unknown, 0) -> 0
    static func clipStart(durationSeconds: Double) -> Double {
        if durationSeconds >= 90 { return 30 }
        if durationSeconds >= 40 { return 10 }
        return 0
    }

    // How long the clip is: `WakeAlarmRules.clipSeconds`, or less when the song ends first.
    // Never below 0. (duration 0 means unknown: use clipSeconds.)
    //   duration 200, start 30 -> 28;   duration 45, start 10 -> 28;   duration 20, start 0 -> 20
    static func clipLength(durationSeconds: Double, start: Double) -> Double {
        if durationSeconds <= 0 { return WakeAlarmRules.clipSeconds }
        return max(0, min(WakeAlarmRules.clipSeconds, durationSeconds - start))
    }

    // The loudness to apply at `t` seconds into a clip of `length` seconds.
    // Fade in: from `fadeInFrom` (0.2) at t = 0 up to 1.0 at t = 4, straight line.
    // Fade out: from 1.0 at `length - 1.5` down to 0.0 at `length`, straight line.
    // Where both apply, the smaller wins. Outside 0...length clamp t into it.
    //   length 28: t 0 -> 0.2;  t 2 -> 0.6;  t 4 -> 1.0;  t 10 -> 1.0;  t 27.25 -> 0.5;  t 28 -> 0.0
    //   length 3:  t 1.5 -> 0.5 (fade in says 0.5, fade out says 1.0)
    static func fadeGain(at t: Double, length: Double) -> Float {
        if length <= 0 { return 0 }
        let time = min(max(t, 0), length)
        // Fade in: straight line from fadeInFrom up to 1.
        let fadeIn = Double(WakeAlarmRules.fadeInFrom)
            + (1 - Double(WakeAlarmRules.fadeInFrom)) * min(time / WakeAlarmRules.fadeInSeconds, 1)
        // Fade out: straight line from 1 down to 0 over the last fadeOutSeconds.
        let outStart = length - WakeAlarmRules.fadeOutSeconds
        let fadeOut = time >= outStart ? (length - time) / WakeAlarmRules.fadeOutSeconds : 1
        return Float(max(0, min(fadeIn, fadeOut)))
    }
}

// The saved alarms, one small JSON file. Reading bad or missing data gives an empty list.
struct WakeAlarmStore {
    let file: URL

    static func defaultFile() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("wake-alarms.json")
    }

    func load() -> [WakeAlarm] {
        guard let data = try? Data(contentsOf: file),
              let alarms = try? JSONDecoder().decode([WakeAlarm].self, from: data) else { return [] }
        return alarms
    }

    // Writes atomically, creating the folder when needed. Errors are ignored (logged by the caller).
    func save(_ alarms: [WakeAlarm]) {
        guard let data = try? JSONEncoder().encode(alarms) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
