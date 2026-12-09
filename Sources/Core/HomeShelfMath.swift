import Foundation

// Batch 8 (L2): rules for the new Home shelves. Pure, no I/O.
enum HomeShelfMath {
    // An unreleased era: the album title's first non-space character is "*" and a name follows it
    // (the user's tag style, DESIGN.md "Moving covers").
    // Examples: "*Midnights" -> true, "  *Lover" -> true, "Midnights" -> false, "*" -> false, "* " -> false, "Lover*" -> false, "" -> false.
    static func isUnreleasedEra(_ albumTitle: String) -> Bool {
        false // TODO(L2)
    }

    // The name without the star and surrounding spaces. Examples: "*Midnights" -> "Midnights", " * Lover " -> "Lover", "Red" -> "Red".
    static func eraName(_ albumTitle: String) -> String {
        albumTitle // TODO(L2)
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
        [] // TODO(L2)
    }
}
