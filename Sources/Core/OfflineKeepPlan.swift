import Foundation

// Batch 8 (L4): which songs Gufy keeps offline by itself (auto-download favourites, keep recent songs).
// Album and playlist downloads the person asked for are never part of this; callers pass only auto ones.
enum OfflineKeepPlan {
    // liked: song keys of liked songs. recent: song keys played, newest first, may repeat.
    // Result: liked (only when autoFavourites) plus the first `keepRecent` DISTINCT keys of recent.
    // keepRecent <= 0 = none from recent.
    // Examples:
    //   liked ["a","b"], recent ["c","d","c","e"], keepRecent 2, auto true  -> {"a","b","c","d"}
    //   same, keepRecent 3 -> {"a","b","c","d","e"}
    //   same, keepRecent 0, auto false -> {}
    //   liked ["a"], recent ["a","f"], keepRecent 1, auto false -> {"a"}
    static func wanted(liked: [String], recent: [String], keepRecent: Int, autoFavourites: Bool) -> Set<String> {
        // Start with liked songs (only if auto-downloading favourites is on).
        let out = autoFavourites ? Set(liked) : Set<String>()
        // Add the first keepRecent distinct recently-played keys (newest first).
        var seen = Set<String>()
        for key in recent {
            if seen.count >= keepRecent { break }
            seen.insert(key)
        }
        return out.union(seen)
    }

    // Auto-downloaded songs that are no longer wanted: autoDownloaded minus wanted.
    // Example: auto {"a","b","c"}, wanted {"b","z"} -> {"a","c"}.
    static func toRemove(autoDownloaded: Set<String>, wanted: Set<String>) -> Set<String> {
        autoDownloaded.subtracting(wanted)
    }

    // Songs to fetch: wanted minus what is already on the phone (any kind of download).
    // Example: wanted {"a","b"}, onPhone {"b"} -> {"a"}.
    static func toFetch(wanted: Set<String>, onPhone: Set<String>) -> Set<String> {
        wanted.subtracting(onPhone)
    }
}
