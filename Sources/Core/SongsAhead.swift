import Foundation

// "Songs kept ready": how many songs after the current one are downloaded ahead of time.
enum SongsAhead {
    static let key = "playback.songsAhead"
    static let choices = [2, 5, 10, 25]
    static let standard = 5
    // Extra songs are not fetched when the phone has less free space than this.
    static let minFreeBytes: Int64 = 2_000_000_000

    // The number to use. Low Data Mode (`constrained`) -> 2. A stored value that is not one of `choices`
    // (or nothing stored) -> `standard`.
    // Examples: (25, true) -> 2; (7, false) -> 5; (nil, false) -> 5; (10, false) -> 10.
    static func count(stored: Int?, constrained: Bool) -> Int {
        if constrained { return 2 }
        if let value = stored, choices.contains(value) { return value }
        return standard
    }

    // The song cache size that goes with a choice: 25 -> 2_000_000_000, anything else -> 1_000_000_000.
    static func cacheLimit(count: Int) -> Int64 {
        return count == 25 ? 2_000_000_000 : 1_000_000_000
    }

    // Whether the song at `position` in the fetch list may be downloaded now. Positions 0, 1 and 2 are the
    // current song and the next two: always true (playback needs them). Later ones only while
    // cacheBytes < limit and freeBytes >= minFreeBytes.
    // Examples: (0, 5e9, 1e9, 0) -> true; (3, 500_000_000, 1_000_000_000, 3_000_000_000) -> true;
    // (3, 1_000_000_000, 1_000_000_000, 3_000_000_000) -> false; (3, 0, 1_000_000_000, 1_999_999_999) -> false.
    static func mayFetch(position: Int, cacheBytes: Int64, limit: Int64, freeBytes: Int64) -> Bool {
        if position <= 2 { return true }
        return cacheBytes < limit && freeBytes >= minFreeBytes
    }

    // Why a fetch was refused, for the log: "cache full" when cacheBytes >= limit, else "disk low".
    static func stopReason(cacheBytes: Int64, limit: Int64) -> String {
        return cacheBytes >= limit ? "cache full" : "disk low"
    }
}
