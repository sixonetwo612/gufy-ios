import Foundation

// Batch 8 (B4): "On this day" on Home. Songs played on today's month and day in earlier years. Pure, no I/O.
enum OnThisDay {
    // True when `date` has today's month and day (in `calendar`) in a strictly earlier year.
    // A Feb 29 play also counts on Feb 28 when today's year has no Feb 29.
    static func matches(_ date: Date, today: Date, calendar: Calendar) -> Bool {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        let t = calendar.dateComponents([.year, .month, .day], from: today)
        guard let dy = d.year, let dm = d.month, let dd = d.day,
              let ty = t.year, let tm = t.month, let td = t.day, dy < ty else { return false }
        if dm == tm && dd == td { return true }
        if dm == 2 && dd == 29 && tm == 2 && td == 28 {
            let daysInFeb = calendar.range(of: .day, in: .month, for: today)?.count ?? 28
            return daysInFeb == 28
        }
        return false
    }

    // How many years back `date` is: 2025 vs today 2026 -> 1.
    static func yearsAgo(_ date: Date, today: Date, calendar: Calendar) -> Int {
        return calendar.component(.year, from: today) - calendar.component(.year, from: date)
    }

    // One entry per song (its most recent matching earlier-year play), fewest years ago first,
    // ties by key ascending, at most `limit`.
    static func pick(plays: [(key: String, at: Date)], today: Date, calendar: Calendar,
                     limit: Int = 10) -> [(key: String, yearsAgo: Int)] {
        var latest: [String: Date] = [:]
        for play in plays where matches(play.at, today: today, calendar: calendar) {
            if let old = latest[play.key], old >= play.at { continue }
            latest[play.key] = play.at
        }
        let entries = latest.map { (key: $0.key, yearsAgo: yearsAgo($0.value, today: today, calendar: calendar)) }
        let sorted = entries.sorted { a, b in
            if a.yearsAgo != b.yearsAgo { return a.yearsAgo < b.yearsAgo }
            return a.key < b.key
        }
        return Array(sorted.prefix(max(limit, 0)))
    }
}
