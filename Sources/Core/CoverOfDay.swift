import Foundation

// "Cover of the day": one album for the whole local day, picked from the album keys and the day alone.
enum CoverOfDay {
    /// The local day as a number that goes up by exactly 1 each midnight.
    static func day(_ date: Date, calendar: Calendar = .current) -> Int {
        // (Calendar's own "day number" counts in London time, so shift by the time zone ourselves.)
        let local = date.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int((local / 86_400).rounded(.down))
    }

    /// The album key for `day`, nil when there are no albums. The order of `keys` does not matter.
    ///
    /// Every key belongs to the "even days" or the "odd days" half, so two days in a row never show the
    /// same album. Within the half the lowest hash of day + key wins, so a new album changes the pick only
    /// when it wins itself.
    static func pick(keys: [String], day: Int) -> String? {
        let half = keys.filter { Int(hash($0) & 1) == day & 1 }
        if !half.isEmpty && half.count < keys.count {
            return half.min { (hash("\(day)|\($0)"), $0) < (hash("\(day)|\($1)"), $1) }
        }
        // A very small library where every key fell in the same half: just take turns.
        let sorted = keys.sorted()
        return sorted.isEmpty ? nil : sorted[day % sorted.count]
    }

    /// A hash that is the same on every launch (Swift's own is not).
    private static func hash(_ text: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
        // mix the bits well, so keys that differ by one letter land far apart
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        return h ^ (h >> 31)
    }
}
