import Foundation

// Batch 9a (B2, hard): what changed on a tracker tab between two reads (desktop: secret_player/src/tracker_news.rs).
// Pure functions, no network or disk. Pinned by Tests/TrackerNewsTests.swift.
// The store calls diff only when it has an earlier read of the same tab: the first read is saved without news.
enum TrackerNews {
    // A feed keeps at most this many items (the newest).
    static let kept = 500
    // More changes than this in one read means the sheet was laid out again: one summary item instead of a list.
    static let relaidLimit = 300
    // Lowercased headings whose changes are never news.
    static let quietHeadings: Set<String> = ["link(s)", "links"]
    // Lowercased headings that say which song a row is; they are never news either.
    static let identityHeadings: Set<String> = ["era", "rec. era", "rel. era", "name"]

    // Folds case and accents and trims: " Ünreleased " -> "unreleased".
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // The key that pairs one song across two reads: fold(era) + "\u{1f}" + fold(first line of title).
    // songKey(era: " Lyfe ", title: "Grind\n(prod. X)") -> "lyfe\u{1f}grind".
    static func songKey(era: String, title: String) -> String {
        // TODO(B2)
        return ""
    }

    // Whether changes under this heading are news: its trimmed, lowercased form is in neither quietHeadings nor
    // identityHeadings. "Quality" -> true; "Link(s)", "LINKS", "Era", "Rec. Era", "Name" -> false.
    static func telling(_ heading: String) -> Bool {
        // TODO(B2)
        return false
    }

    // A value shortened for a news line: the first 90 characters, plus "..." when it was longer.
    static func short(_ value: String) -> String {
        // TODO(B2)
        return value
    }

    // The detail line of a new song: [song.kind, song.cell("Quality"), song.leakDate], the non-empty ones, joined " · ".
    // kind "OG File", Quality "CD Quality", leakDate "Sep 9, 2024" -> "OG File · CD Quality · Sep 9, 2024"; none -> "".
    static func about(_ song: TrackerSong) -> String {
        // TODO(B2)
        return ""
    }

    // Whether two reads of a song say the same: their telling cells as (lowercased heading, value) pairs, sorted,
    // are equal. A change only under a quiet heading (a new link) keeps a song the same.
    static func sameCells(_ a: TrackerSong, _ b: TrackerSong) -> Bool {
        // TODO(B2)
        return false
    }

    // What changed in a song, as lines for the news detail:
    //  1. For each telling cell of `now`, in its order, whose value differs from `before`'s cell under the same
    //     heading (headings compared lowercased; a missing cell differs): "<now's heading>: short(value)".
    //  2. Then for each telling cell of `before`, in its order, whose heading `now` lacks: "<before's heading>: cleared".
    // before [Quality: Snippet, Leak Date: Jan 1], now [Quality: CD Quality, Notes: x]
    //   -> ["Quality: CD Quality", "Notes: x", "Leak Date: cleared"].
    static func changes(before: TrackerSong, now: TrackerSong) -> [String] {
        // TODO(B2)
        return []
    }

    // The news between two reads of one tab, every item stamped `at`. Algorithm (keep it exactly; the tests pin it):
    //  - Era names match by fold. oldGroups: for each old era in order, each song in order, songKey(era.name, title)
    //    -> (that old era's name, [songs]) in first-appearance order of keys.
    //  - still = empty set of keys; found = [].
    //  - For each new era in order:
    //      * If no old era has the same folded name: found += .newEra(era: era.name, title: era.name,
    //        detail: "1 song" / "N songs"); add every song's key to `still`; next era.
    //      * Else group the era's songs by songKey, keys in first-appearance order. For each key, in order:
    //        compare(era: era.name, before: oldGroups[key]?.songs ?? [], now: group), add key to `still`.
    //  - compare: left = before. For each now-song in order, remove the FIRST left song with sameCells, or else
    //    append the now-song to `moved`. Then for i in moved's indices: if i < left.count, it is the same song
    //    changed: lines = changes(before: left[i], now: moved[i]); if lines is not empty, found += .changed(era,
    //    title: moved[i].displayTitle, detail: lines joined "; "). Else found += .newSong(era, title: displayTitle,
    //    detail: about(song)). Each left song past moved.count: found += .gone(era, title: displayTitle, detail: "").
    //  - For each oldGroups key in order that is not in `still` and whose old era name (folded) is still a new era:
    //    found += .gone(era: old era name, title: displayTitle, detail: "") for each of its songs. (An era taken off
    //    as a whole makes no news.)
    //  - If found.count > relaidLimit: return one item .changed(era: "", title: "The sheet was laid out again",
    //    detail: "<found.count> changes at once, too many to list").
    //  - Else return found sorted by kind, keeping order within a kind: newEra, newSong, changed, gone.
    static func diff(old: [TrackerEra], new: [TrackerEra], at: Double) -> [TrackerNewsItem] {
        // TODO(B2)
        return []
    }

    // The feed with `items` appended after its own (oldest first), keeping only the newest `kept`. seenAt is kept.
    static func merged(_ feed: TrackerNewsFeed, adding items: [TrackerNewsItem]) -> TrackerNewsFeed {
        // TODO(B2)
        return feed
    }
}
