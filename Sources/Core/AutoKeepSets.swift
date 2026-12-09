import Foundation

// Batch 8 (B6): helpers for the songs Gufy keeps by itself, next to the albums and playlists the person asked for.
enum AutoKeepSets {
    // The auto songs that no requested album or playlist lists: the only ones that are "auto only".
    // Example: auto {"a","b"}, groups list ["b","c"] -> {"a"}.
    static func autoOnly(auto: Set<String>, groups: [DownloadGroup]) -> Set<String> {
        var requested = Set<String>()
        for group in groups { requested.formUnion(group.trackKeys) }
        return auto.subtracting(requested)
    }

    // Songs that are safe to delete now: auto songs that are no longer wanted AND not part of a requested group.
    // Example: auto {"a","b","c"}, wanted {"b"}, groups list ["c"] -> {"a"}.
    static func removable(auto: Set<String>, wanted: Set<String>, groups: [DownloadGroup]) -> Set<String> {
        let gone = OfflineKeepPlan.toRemove(autoDownloaded: auto, wanted: wanted)
        return autoOnly(auto: gone, groups: groups)
    }

    // Newest-first song keys from "last played" times (seconds since 1970; 0 or less = never played).
    // Ties are ordered by key so the result is always the same.
    // Example: ["a": 5, "b": 9, "c": 0, "d": 5] -> ["b","a","d"].
    static func recentKeys(lastPlayed: [String: Int]) -> [String] {
        return lastPlayed.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { $0.key }
    }
}
