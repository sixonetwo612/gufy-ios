import Foundation

// Batch 9a (B2, hard): is a sheet song in the library? (desktop: secret_player/src/matching.rs, likeness).
// Pure functions. Pinned by Tests/TrackerMatchTests.swift.
enum TrackerMatch {
    // A library song counts as the sheet song from this likeness up.
    static let playableScore = 90

    // Folds case and accents and trims.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Whether a Unicode scalar is dropped as emoji: U+1F000...U+1FAFF, U+2600...U+27FF, U+2B00...U+2BFF, U+FE0F, U+200D.
    static func isEmojiScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1F000...0x1FAFF, 0x2600...0x27FF, 0x2B00...0x2BFF, 0xFE0F, 0x200D: return true
        default: return false
        }
    }

    // A title compared as a whole: its first line without emoji scalars, folded, runs of whitespace made one space,
    // trimmed. "⭐  Big   Dog\nalt" -> "big dog".
    static func wholeTitle(_ title: String) -> String {
        let words = firstLineWithoutEmoji(title).split(whereSeparator: { $0.isWhitespace })
        return fold(words.joined(separator: " "))
    }

    // The words of a title: its first line without emoji scalars; if it contains " - ", the part after the first
    // " - " (when that part, trimmed, is not empty); folded; text inside ( ), [ ] and { } dropped, nested too (an
    // unmatched closing bracket is ignored); every other character that is not a letter or number becomes a space;
    // split on whitespace.
    // "Grind (prod. Chris Lucci)" -> ["grind"]; "⭐ Big Dog - Woah [v2]" -> ["woah"]; "Café Nights!" -> ["cafe", "nights"].
    static func plainWords(_ title: String) -> [String] {
        var line = firstLineWithoutEmoji(title)
        if let dash = line.range(of: " - ") {
            let after = String(line[dash.upperBound...])
            if !after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { line = after }
        }
        // Drop bracketed text (nested too); an unmatched closing bracket just becomes a space.
        var kept = ""
        var depth = 0
        for ch in fold(line) {
            if "([{".contains(ch) {
                depth += 1
            } else if ")]}".contains(ch) {
                if depth > 0 { depth -= 1 } else { kept.append(" ") }
            } else if depth == 0 {
                kept.append(ch)
            }
        }
        return splitWords(kept)
    }

    // The first line of a title with emoji scalars removed.
    private static func firstLineWithoutEmoji(_ title: String) -> String {
        let first = title.components(separatedBy: .newlines).first ?? ""
        var scalars = String.UnicodeScalarView()
        for s in first.unicodeScalars where !isEmojiScalar(s) { scalars.append(s) }
        return String(scalars)
    }

    // Words made of letters and numbers; everything else separates them.
    private static func splitWords(_ text: String) -> [String] {
        var spaced = String.UnicodeScalarView()
        for s in text.unicodeScalars {
            spaced.append(CharacterSet.alphanumerics.contains(s) ? s : " ")
        }
        return String(spaced).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    // How alike two titles are, 0...100:
    //  - 0 when either plainWords is empty.
    //  - 100 when wholeTitle(a) == wholeTitle(b).
    //  - 98 when the words joined with " " are equal.
    //  - Else min(97, max(overlap, within)) where, with A and B the SETS of words and shared = |A ∩ B|,
    //    overlap = shared * 100 / (|A| + |B| - shared) (whole-number division), and with the joined words s (shorter,
    //    by characters; a if equal) and l (the other): within = 60 + 30 * s.count / l.count when l contains s, else 0.
    // ("Get Busy", "Get Busy Remix") -> 77; ("Money So Big", "Big Money") -> 66; ("Money Big", "Big Money") -> 97.
    static func likeness(_ a: String, _ b: String) -> Int {
        likeness(aWords: plainWords(a), aWhole: wholeTitle(a), bWords: plainWords(b), bWhole: wholeTitle(b))
    }

    // The same, with the words and whole titles already worked out (the matcher keeps them for the library side).
    fileprivate static func likeness(aWords: [String], aWhole: String, bWords: [String], bWhole: String) -> Int {
        if aWords.isEmpty || bWords.isEmpty { return 0 }
        if aWhole == bWhole { return 100 }
        let joinedA = aWords.joined(separator: " ")
        let joinedB = bWords.joined(separator: " ")
        if joinedA == joinedB { return 98 }
        let setA = Set(aWords)
        let setB = Set(bWords)
        let shared = setA.intersection(setB).count
        let overlap = shared * 100 / (setA.count + setB.count - shared)
        let (s, l) = joinedB.count < joinedA.count ? (joinedB, joinedA) : (joinedA, joinedB)
        let within = l.contains(s) ? 60 + 30 * s.count / l.count : 0
        return min(97, max(overlap, within))
    }

    // Whether a library song is by `artist`: the words of fold(artist) (letters and numbers; anything else splits)
    // are not empty and appear as a run, in order, inside the words of track.artist or of track.trackArtist.
    // "Yeat" matches artist "Yeat" and trackArtist "Yeat & Drake"; "Ye" does not match "Yeat"; "Beyonce" matches "Beyoncé".
    static func artistMatches(_ track: Track, artist: String) -> Bool {
        let wanted = splitWords(fold(artist))
        if wanted.isEmpty { return false }
        return containsRun(splitWords(fold(track.artist)), wanted) || containsRun(splitWords(fold(track.trackArtist)), wanted)
    }

    // Whether `run` appears inside `words` as consecutive words, in order.
    private static func containsRun(_ words: [String], _ run: [String]) -> Bool {
        if run.count > words.count { return false }
        for start in 0...(words.count - run.count) where Array(words[start..<start + run.count]) == run {
            return true
        }
        return false
    }
}

// Finds sheet songs in the library. Build it once per artist (off the main thread for a big library), then ask per song.
struct TrackerMatcher {
    // Only the tracks for which TrackerMatch.artistMatches(track, artist:) holds, with whatever per-track data makes
    // track(for:) fast (precomputed words and whole titles).
    init(artist: String, tracks: [Track]) {
        self.entries = tracks.filter { TrackerMatch.artistMatches($0, artist: artist) }.map {
            Entry(track: $0, words: TrackerMatch.plainWords($0.title), whole: TrackerMatch.wholeTitle($0.title))
        }
    }

    // A kept track with its precomputed title data.
    private struct Entry {
        let track: Track
        let words: [String]
        let whole: String
    }
    private let entries: [Entry]

    // The library song for a sheet title: the kept track with the highest TrackerMatch.likeness(title, track.title),
    // if that is at least TrackerMatch.playableScore; the first in library order on a tie. Nil when none.
    func track(for title: String) -> Track? {
        let words = TrackerMatch.plainWords(title)
        let whole = TrackerMatch.wholeTitle(title)
        var best: Track? = nil
        var bestScore = TrackerMatch.playableScore - 1
        for entry in entries {
            let score = TrackerMatch.likeness(aWords: words, aWhole: whole, bWords: entry.words, bWhole: entry.whole)
            if score > bestScore {
                bestScore = score
                best = entry.track
            }
        }
        return best
    }
}
