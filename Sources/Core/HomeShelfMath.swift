import Foundation

// Batch 8 (L2): rules for the new Home shelves. Pure, no I/O.
enum HomeShelfMath {
    // An unreleased era: the album title's first non-space character is "*" and a name follows it
    // (the user's tag style, DESIGN.md "Moving covers").
    // Examples: "*Midnights" -> true, "  *Lover" -> true, "Midnights" -> false, "*" -> false, "* " -> false, "Lover*" -> false, "" -> false.
    static func isUnreleasedEra(_ albumTitle: String) -> Bool {
        let t = albumTitle.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("*") else { return false }
        let rest = String(t.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        return !rest.isEmpty
    }

    // The name without the star and surrounding spaces. Examples: "*Midnights" -> "Midnights", " * Lover " -> "Lover", "Red" -> "Red".
    static func eraName(_ albumTitle: String) -> String {
        var name = albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("*") {
            name = String(name.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return name
    }

    // Albums started but not finished, best first.
    // played: album key -> keys of its songs played at least once. trackCounts: album key -> number of songs.
    // share = played.count / trackCount. Kept when trackCount > 0 and minShare <= share < 1.
    // Order: higher share first, ties by album key ascending. At most `limit`.
    // Examples (minShare 0.25):
    //   played ["a": {"1","2"}], counts ["a": 4] -> ["a"]                (0.5)
    //   played ["b": {"1"}], counts ["b": 10] -> []                      (0.1 < 0.25)
    //   played ["c": {"1","2"}], counts ["c": 2] -> []                   (finished)
    //   played ["d": {"1","2","3"}], counts ["d": 2] -> []               (bad data, share >= 1)
    //   played ["e": {"1"}], counts [:] -> []                            (count unknown)
    //   played ["x": {"1"}, "y": {"1","2","3"}, "z": {"1"}], counts all 4 -> ["y", "x", "z"]
    //   same with limit 2 -> ["y", "x"]
    static func albumsNotFinished(played: [String: Set<String>], trackCounts: [String: Int],
                                  minShare: Double = 0.25, limit: Int = 12) -> [String] {
        // Keep albums that are started (share >= minShare) but not finished (share < 1).
        var kept: [(album: String, share: Double)] = []
        for (album, songs) in played {
            guard let n = trackCounts[album], n > 0 else { continue }
            let share = Double(songs.count) / Double(n)
            if share >= minShare && share < 1 {
                kept.append((album, share))
            }
        }
        // Higher share first; ties broken by album key ascending.
        kept.sort { a, b in
            if a.share != b.share { return a.share > b.share }
            return a.album < b.album
        }
        return Array(kept.prefix(max(limit, 0)).map { $0.album })
    }
}
