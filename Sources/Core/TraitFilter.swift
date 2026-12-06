import Foundation

// Search by tempo, key or mood (Search screen chips). Pure functions, no UI, safe off the main thread.
enum TraitFilter {
    static let maxResults = 200

    // True when any chip is set.
    static func isActive(tempo: TempoBand?, key: Int?, fitsKey: Int?, mood: Mood?) -> Bool {
        return tempo != nil || key != nil || fitsKey != nil || mood != nil
    }

    // Does a song pass every chip that is set? With no chip set every song passes;
    // with a chip set a song without traits never passes.
    // - tempo: the song's bpm is in the band
    // - key: the song's key is exactly this key (0...23)
    // - fitsKey: KeyMatch.distance(song key, fitsKey) <= 0.4 (same key, relative key or a fifth away)
    // - mood: Mood.of(traits) is this mood
    static func matches(_ traits: SongTraits?, tempo: TempoBand?, key: Int?, fitsKey: Int?, mood: Mood?) -> Bool {
        guard isActive(tempo: tempo, key: key, fitsKey: fitsKey, mood: mood) else { return true }
        guard let traits else { return false }
        if let tempo, !tempo.contains(traits.bpm) { return false }
        if let key, traits.key != key { return false }
        if let fitsKey, KeyMatch.distance(traits.key, fitsKey) > 0.4 { return false }
        if let mood, Mood.of(traits) != mood { return false }
        return true
    }

    // All 24 keys in Camelot order: 1A, 1B, 2A, 2B ... 12A, 12B (as key numbers 0...23).
    static var camelotKeys: [Int] {
        return (0..<24).sorted { a, b in
            let (na, nb) = (number(of: a), number(of: b))
            if na != nb { return na < nb }
            return a >= 12 && b < 12     // A (minor) before B (major)
        }
    }

    private static func number(of key: Int) -> Int {
        return Int(SongTraits.camelot(key: key).dropLast()) ?? 0
    }

    // The small line under a song, e.g. "8A · 124 BPM · Intense". Unknown parts are left out.
    static func detailLine(_ traits: SongTraits) -> String {
        var parts: [String] = []
        if let camelot = traits.camelot { parts.append(camelot) }
        if let bpm = traits.bpm { parts.append("\(Int(bpm.rounded())) BPM") }
        parts.append(Mood.of(traits).title)
        return parts.joined(separator: " · ")
    }

    // Songs that pass the chips (and hold `text` in title, artist, song artist or album, when text is not empty),
    // sorted by title, at most `limit`. `total` is how many matched before the cap.
    static func select(_ items: [(track: Track, traits: SongTraits?)], text: String,
                       tempo: TempoBand?, key: Int?, fitsKey: Int?, mood: Mood?,
                       limit: Int = TraitFilter.maxResults) -> (tracks: [Track], total: Int) {
        let needle = LibraryIndex.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        func has(_ value: String) -> Bool { LibraryIndex.fold(value).contains(needle) }
        var found: [(sortKey: String, track: Track)] = []
        for item in items {
            guard matches(item.traits, tempo: tempo, key: key, fitsKey: fitsKey, mood: mood) else { continue }
            let t = item.track
            if !needle.isEmpty && !(has(t.title) || has(t.artist) || has(t.trackArtist) || has(t.album)) { continue }
            found.append((LibraryIndex.fold(t.title), t))
        }
        found.sort { a, b in
            if a.sortKey != b.sortKey { return a.sortKey < b.sortKey }
            return a.track.key < b.track.key
        }
        return (found.prefix(limit).map { $0.track }, found.count)
    }
}
