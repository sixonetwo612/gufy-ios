import Foundation

// One song found by a lyrics search, with the line that matched.
struct LyricHit: Equatable {
    let trackKey: String
    let line: String
}

// A small search index over lyrics that are already saved on the phone: song key -> its text lines.
// LyricsStore keeps it in Caches/lyrics/index.json. Pure logic, safe off the main thread.
struct LyricIndex: Codable, Equatable {
    static let minLength = 3        // shorter search text finds nothing
    static let maxHits = 50

    private(set) var entries: [String: [String]] = [:]

    // Saves a song's lines (blank lines dropped, others trimmed). Replaces what was there; no lines removes the song.
    mutating func set(trackKey: String, lines: [String]) {
        let clean = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if clean.isEmpty { entries[trackKey] = nil } else { entries[trackKey] = clean }
    }

    mutating func remove(trackKey: String) {
        entries[trackKey] = nil
    }

    var count: Int { entries.count }

    // The search text as it is compared: letters folded (case and accents ignored), trimmed.
    static func needle(_ text: String) -> String {
        return LibraryIndex.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // The first line that holds the text (ignoring case and accents), or nil.
    static func matchingLine(in lines: [String], needle: String) -> String? {
        guard !needle.isEmpty else { return nil }
        return lines.first { LibraryIndex.fold($0).contains(needle) }
    }

    // Songs whose lyrics hold `text`, in song-key order, at most `limit`. Under 3 letters finds nothing.
    func search(_ text: String, limit: Int = LyricIndex.maxHits) -> [LyricHit] {
        let needle = LyricIndex.needle(text)
        guard needle.count >= LyricIndex.minLength else { return [] }
        var hits: [LyricHit] = []
        for key in entries.keys.sorted() {
            if let line = LyricIndex.matchingLine(in: entries[key] ?? [], needle: needle) {
                hits.append(LyricHit(trackKey: key, line: line))
                if hits.count >= limit { break }
            }
        }
        return hits
    }

    // An index where every song has the built-in fake lyrics (for -FakePlex).
    static func fake(trackKeys: [String]) -> LyricIndex {
        var index = LyricIndex()
        for key in trackKeys { index.set(trackKey: key, lines: FakeLyricsSource.lines) }
        return index
    }
}
