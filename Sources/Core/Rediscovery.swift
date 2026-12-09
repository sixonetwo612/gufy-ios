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
        // TODO(B1)
        return ""
    }

    // Today's pick, or nil when no song is forgotten.
    // Candidates: usage entries whose key is in `playable`, total >= minPlays, lastPlayed > 0,
    //   now - lastPlayed >= quietSeconds, last30 == 0.
    // Sort by total (most first), then key (ascending); keep the first poolSize.
    // Pick index Int(Format.fnv1a64(day) % UInt64(pool.count)), so a day always gives the same song.
    // plays = total, lastPlayed = lastPlayed, reason = reason(plays:lastPlayed:calendar:).
    static func pick(usage: [String: TrackUsage], playable: Set<String>, day: String, now: Int,
                     calendar: Calendar) -> RediscoveryPick? {
        // TODO(B1)
        return nil
    }

    // "Played 12 times, last in November 2023." Month in English (en_US_POSIX "MMMM yyyy") in calendar's time zone.
    // One play: "Played once, last in ..."; two: "Played twice, last in ...".
    // Example (UTC): plays 12, lastPlayed 1_700_000_000 -> "Played 12 times, last in November 2023."
    static func reason(plays: Int, lastPlayed: Int, calendar: Calendar) -> String {
        // TODO(B1)
        return ""
    }
}
