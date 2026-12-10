import Foundation

// Batch 9e (Album story mode): the cards shown between the songs of an album played as a story.
// Pure; pinned by AlbumStoryTests. TODO(L2): bodies below are stubs; fill them to the doc comments.
enum AlbumStory {
    // The tracker era an album is: TrackerMatch.fold(albumTitle) equal to TrackerMatch.fold of the era's
    // name or of any of era.names. First match in `eras` order wins; nil when none (or an empty title).
    // "Bully" vs eras ["Vultures", "BULLY "] -> the second; "Bullý" also matches "Bully".
    static func matchEra(albumTitle: String, eras: [TrackerEra]) -> TrackerEra? {
        nil // TODO(L2)
    }

    // The era story's first sentence: trimmed, up to and including the first ". " / "! " / "? " (the
    // space dropped) or the whole text. If that is longer than 140 characters: take its first 139
    // characters, cut those back to before their last space (when they have one), add "…".
    // "" stays "". "Made in Tokyo. Then lost." -> "Made in Tokyo."
    // 40 x "word " (no full stop) -> 27 words joined by spaces (134 characters) + "…".
    static func firstSentence(_ story: String) -> String {
        "" // TODO(L2)
    }

    // One card per track, in the given order. For the song at index i of n:
    //   id = track.key, heading = "Song \(i + 1) of \(n)", title = track.title,
    //   facts, in this order, empty lines skipped, at most 3:
    //     1. i == 0: firstSentence(era.story) when non-empty, else "Released in \(year)" when year is set
    //        (year = albumYear ?? track.year).
    //     2. the era song: the first era.songs entry whose TrackerMatch.fold(displayTitle) equals
    //        TrackerMatch.fold(track.title) -> its notes, trimmed, through firstSentence.
    //     3. plays[track.key] ?? 0: 0 -> "First time you hear it", 1 -> "You've played it once",
    //        k -> "You've played it \(k) times".
    //     4. i == n - 1 (and n > 1): "Last song of the album".
    //   pictureURL = eraPicture on every card (nil stays nil).
    static func cards(tracks: [Track], albumYear: Int?, era: TrackerEra?, eraPicture: String?,
                      plays: [String: Int]) -> [StoryCard] {
        [] // TODO(L2)
    }
}
