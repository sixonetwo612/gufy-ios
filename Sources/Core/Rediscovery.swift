import Foundation

// Batch 9d: one forgotten song a day (pure). Pinned by RediscoveryTests. Builder B1.
enum Rediscovery {
    // A song counts as forgotten with at least this many plays...
    static let minPlays = 5
    // ...and no play for this long (and none in the last 30 days).
    static let quietSeconds = 90 * 86_400
    // The pick is made among this many forgotten songs with the most plays.
    static let poolSize = 30

    // "yyyy-MM-dd" of `date` in `calendar` (its time zone), e.g. "2026-12-09". Gregorian digits, never localised.
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // Today's pick, or nil when no song is forgotten.
    // Candidates: usage entries whose key is in `playable`, total >= minPlays, lastPlayed > 0,
    //   now - lastPlayed >= quietSeconds, last30 == 0.
    // Sort by total (most first), then key (ascending); keep the first poolSize.
    // Pick index Int(Format.fnv1a64(day) % UInt64(pool.count)), so a day always gives the same song.
    // plays = total, lastPlayed = lastPlayed, reason = reason(plays:lastPlayed:calendar:).
    static func pick(usage: [String: TrackUsage], playable: Set<String>, day: String, now: Int,
                     calendar: Calendar) -> RediscoveryPick? {
        // Forgotten songs that are in the library.
        let candidates = usage.filter { key, u in
            playable.contains(key) && u.total >= minPlays && u.lastPlayed > 0
                && now - u.lastPlayed >= quietSeconds && u.last30 == 0
        }
        // Most played first, ties by key; keep the top poolSize.
        let sorted = candidates.sorted { a, b in
            a.value.total != b.value.total ? a.value.total > b.value.total : a.key < b.key
        }
        let pool = Array(sorted.prefix(poolSize))
        guard !pool.isEmpty else { return nil }
        let chosen = pool[Int(Format.fnv1a64(day) % UInt64(pool.count))]
        return RediscoveryPick(day: day, trackKey: chosen.key, plays: chosen.value.total,
                               lastPlayed: chosen.value.lastPlayed,
                               reason: reason(plays: chosen.value.total, lastPlayed: chosen.value.lastPlayed,
                                              calendar: calendar))
    }

    // "Played 12 times, last in November 2023." Month in English (en_US_POSIX "MMMM yyyy") in calendar's time zone.
    // One play: "Played once, last in ..."; two: "Played twice, last in ...".
    // Example (UTC): plays 12, lastPlayed 1_700_000_000 -> "Played 12 times, last in November 2023."
    static func reason(plays: Int, lastPlayed: Int, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMMM yyyy"
        let month = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(lastPlayed)))
        let times: String
        switch plays {
        case 1: times = "once"
        case 2: times = "twice"
        default: times = "\(plays) times"
        }
        return "Played \(times), last in \(month)."
    }
}
