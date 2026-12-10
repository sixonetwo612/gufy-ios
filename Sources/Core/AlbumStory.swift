import Foundation

// Batch 9e (Album story mode): the cards shown between the songs of an album played as a story.
// Pure; pinned by AlbumStoryTests.
enum AlbumStory {
    // The tracker era an album is: TrackerMatch.fold(albumTitle) equal to TrackerMatch.fold of the era's
    // name or of any of era.names. First match in `eras` order wins; nil when none (or an empty title).
    // "Bully" vs eras ["Vultures", "BULLY "] -> the second; "Bullý" also matches "Bully".
    static func matchEra(albumTitle: String, eras: [TrackerEra]) -> TrackerEra? {
        let wanted = TrackerMatch.fold(albumTitle)
        if wanted.isEmpty { return nil }
        for era in eras {
            let candidates = [era.name] + era.names
            if candidates.contains(where: { TrackerMatch.fold($0) == wanted }) { return era }
        }
        return nil
    }

    // The era story's first sentence: trimmed, up to and including the first ". " / "! " / "? " (the
    // space dropped) or the whole text. If that is longer than 140 characters: take its first 139
    // characters, cut those back to before their last space (when they have one), add "…".
    // "" stays "". "Made in Tokyo. Then lost." -> "Made in Tokyo."
    // 40 x "word " (no full stop) -> 27 words joined by spaces (134 characters) + "…".
    static func firstSentence(_ story: String) -> String {
        let text = story.trimmingCharacters(in: .whitespacesAndNewlines)
        // Find the earliest sentence end: a stop mark followed by a space.
        var cut: String.Index? = nil
        for mark in [". ", "! ", "? "] {
            if let found = text.range(of: mark) {
                let end = text.index(after: found.lowerBound) // keep the mark, drop the space
                if cut == nil || end < cut! { cut = end }
            }
        }
        let sentence = cut.map { String(text[..<$0]) } ?? text
        if sentence.count <= 140 { return sentence }
        // Too long: first 139 characters, cut back to before their last space, then add "…".
        var head = String(sentence.prefix(139))
        if let space = head.lastIndex(of: " ") { head = String(head[..<space]) }
        return head + "…"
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
        let n = tracks.count
        var result: [StoryCard] = []
        for (i, track) in tracks.enumerated() {
            var facts: [String] = []
            // 1. The era's story on the first card, else the release year.
            if i == 0 {
                let story = era.map { firstSentence($0.story) } ?? ""
                if !story.isEmpty {
                    facts.append(story)
                } else if let year = albumYear ?? track.year {
                    facts.append("Released in \(year)")
                }
            }
            // 2. What the tracker notes say about this song.
            if let era = era {
                let wanted = TrackerMatch.fold(track.title)
                if let match = era.songs.first(where: { TrackerMatch.fold($0.displayTitle) == wanted }) {
                    let note = firstSentence(match.notes)
                    if !note.isEmpty { facts.append(note) }
                }
            }
            // 3. How often it was played.
            let count = plays[track.key] ?? 0
            switch count {
            case 0: facts.append("First time you hear it")
            case 1: facts.append("You've played it once")
            default: facts.append("You've played it \(count) times")
            }
            // 4. The last song of an album with more than one song.
            if i == n - 1 && n > 1 { facts.append("Last song of the album") }
            result.append(StoryCard(id: track.key, heading: "Song \(i + 1) of \(n)", title: track.title,
                                    facts: Array(facts.prefix(3)), pictureURL: eraPicture))
        }
        return result
    }
}
