import Foundation

// Batch 9a (L1): an artist's fan count as a short label and a reach tier (desktop: artist_fans.json, also_like.rs).
// Pinned by Tests/FanCountTests.swift.

// How widely known an artist is, from their Deezer fan count.
enum ArtistReach: String, CaseIterable {
    case underground, rising, mainstream

    // "Underground", "Rising", "Mainstream".
    var label: String {
        switch self {
        case .underground: return "Underground"
        case .rising: return "Rising"
        case .mainstream: return "Mainstream"
        }
    }
}

enum FanCount {
    // A count for a small label, rounded DOWN to one decimal, ".0" dropped, a whole number from 100 of a unit up:
    // below 0 -> "0"; below 1,000 as is; then "K" (thousands), "M" (millions), "B" (billions).
    // Integer maths: unit = 1,000 / 1,000,000 / 1,000,000,000; tenths = n / (unit / 10);
    // tenths >= 1000 or tenths % 10 == 0 -> "\(tenths / 10)" + suffix; else "\(tenths / 10).\(tenths % 10)" + suffix.
    // -5 -> "0", 0 -> "0", 950 -> "950", 1000 -> "1K", 1234 -> "1.2K", 1299 -> "1.2K", 25_000 -> "25K",
    // 25_999 -> "25.9K", 250_400 -> "250K", 999_999 -> "999K", 1_000_000 -> "1M", 1_234_567 -> "1.2M",
    // 12_000_000 -> "12M", 150_500_000 -> "150M", 1_500_000_000 -> "1.5B".
    static func short(_ count: Int) -> String {
        if count < 0 { return "0" }
        if count < 1000 { return String(count) }
        // Pick the unit (1,000 / 1,000,000 / 1,000,000,000) and its letter suffix.
        let (unit, suffix): (Int, String)
        if count < 1_000_000 {
            (unit, suffix) = (1_000, "K")
        } else if count < 1_000_000_000 {
            (unit, suffix) = (1_000_000, "M")
        } else {
            (unit, suffix) = (1_000_000_000, "B")
        }
        let tenths = count / (unit / 10)
        if tenths >= 1000 || tenths % 10 == 0 {
            return "\(tenths / 10)" + suffix
        }
        return "\(tenths / 10).\(tenths % 10)" + suffix
    }

    // Below 25,000 fans -> .underground; below 500,000 -> .rising; else .mainstream.
    // 0 -> underground, 24_999 -> underground, 25_000 -> rising, 499_999 -> rising, 500_000 -> mainstream.
    static func reach(fans: Int) -> ArtistReach {
        if fans < 25_000 { return .underground }
        if fans < 500_000 { return .rising }
        return .mainstream
    }

    // The line under an artist's name: "<short> fans · <reach label>", "fan" when the count is exactly 1.
    // 1 -> "1 fan · Underground", 1_234_567 -> "1.2M fans · Mainstream", 30_000 -> "30K fans · Rising".
    static func fansLine(_ fans: Int) -> String {
        let count = fans == 1 ? "1 fan" : short(fans) + " fans"
        return count + " · " + reach(fans: fans).label
    }
}
