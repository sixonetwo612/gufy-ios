import Foundation

// "Suggest less" and "Never suggest" (port of the desktop's suggest.rs). Everything that picks songs by itself
// goes by this list; a song played on purpose (album, playlist, search, queue) still plays. "Less" holds a song
// back two days in three, a different two for each song; "never" holds it back for good.
// Songs are kept by song title + first artist, so every upload of one song counts and another artist's song of
// the same title does not. Pure rules here; the app's copy lives in App/SuggestLessStore.swift.
// Pinned by SuggestLessTests.

enum SuggestLevel: String, Codable, Sendable {
    case less, never

    var title: String { self == .less ? "Suggested less" : "Never suggested" }
}

struct SuggestEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let title: String
    let artist: String
    let level: SuggestLevel
    let added: Int          // seconds since 1970
}

struct SuggestLess: Codable, Equatable, Sendable {
    static let lessEvery: UInt64 = 3   // "less" lets a song through on one day in this many

    private(set) var entries: [SuggestEntry] = []

    func entry(for key: String) -> SuggestEntry? { entries.first { $0.key == key } }

    func level(for key: String) -> SuggestLevel? { entry(for: key)?.level }

    // Sets how a song is suggested. The newest entry goes last. An empty key is ignored.
    mutating func set(key: String, title: String, artist: String, level: SuggestLevel, added: Int) {
        guard !key.isEmpty, self.level(for: key) != level else { return }
        clear(key)
        let firstLine = title.split(whereSeparator: { $0.isNewline }).first.map { String($0) } ?? title
        entries.append(SuggestEntry(key: key, title: firstLine, artist: artist, level: level, added: added))
    }

    // Back to as usual.
    mutating func clear(_ key: String) {
        entries.removeAll { $0.key == key }
    }

    // Puts an entry back as it was (for Undo).
    mutating func restore(_ entry: SuggestEntry) {
        clear(entry.key)
        entries.append(entry)
    }

    // Whether the song with this key is held back on `day` (local days since 1970).
    func isHeldBack(_ key: String, day: Int) -> Bool {
        switch level(for: key) {
        case nil: return false
        case .never: return true
        case .less: return !SuggestLess.lessLetsThrough(key, day: day)
        }
    }

    // MARK: picking

    // The songs without the held-back ones, in the same order.
    func allowed(_ tracks: [Track], day: Int) -> [Track] {
        guard !entries.isEmpty else { return tracks }
        let held = Set(entries.map { $0.key }.filter { isHeldBack($0, day: day) })
        guard !held.isEmpty else { return tracks }
        return tracks.filter { !held.contains(SuggestLess.key(for: $0)) }
    }

    // The smart-next pool without the held-back songs. `tracks` are the songs the pool was made from.
    func allowed(_ pool: [NextSongCandidate], tracks: [Track], day: Int) -> [NextSongCandidate] {
        guard !entries.isEmpty else { return pool }
        let kept = Set(allowed(tracks, day: day).map { $0.key })
        return pool.filter { kept.contains($0.key) }
    }

    // MARK: the day and the spread

    // Days since 1970 where the listener is: "less" moves on at local midnight.
    static func day(of date: Date = Date(), timeZone: TimeZone = .current) -> Int {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        return Int((local / 86_400).rounded(.down))
    }

    // FNV-1a: the same song gets the same days on every start (Swift's own Hasher does not).
    static func spread(_ key: String) -> UInt64 {
        key.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0100_0000_01b3 }
    }

    private static func lessLetsThrough(_ key: String, day: Int) -> Bool {
        let every = Int(lessEvery)
        let dayPart = ((day % every) + every) % every
        return (Int(spread(key) % lessEvery) + dayPart) % every == 0
    }

    // MARK: the song key (desktop naming.rs: song_key and with_artist)

    static func key(for track: Track) -> String {
        key(title: track.title, artist: track.shownArtist)
    }

    static func key(title: String, artist: String) -> String {
        let first = firstArtist(artist)
        return titlePart(title, artist: artist) + "\u{1f}" + (first.isEmpty ? "\u{1e}" : first)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    // A remix or live version is another song; a different take or master is not.
    private static let otherRecordings = ["remix", "live", "acoustic", "instrumental", "slowed", "sped up", "reverb"]
    private static let takes: Set<String> = ["final", "og", "original", "master", "mastered", "demo", "snippet",
                                             "cdq", "hq", "open", "verse", "clean", "explicit", "alt"]
    private static let creditMarkers = ["(prod", "[prod", " prod.", " prod ", ",prod", "-prod", " feat", "(feat",
                                        "[feat", " ft.", "(ft", " featuring", "(with ", "[with "]

    private static func titlePart(_ title: String, artist: String) -> String {
        let firstLine = title.split(whereSeparator: { $0.isNewline }).first.map { String($0) } ?? title
        var text = fold(firstLine)
        // Credits run to the end of the title.
        for marker in creditMarkers {
            if let found = text.range(of: marker) { text = String(text[..<found.lowerBound]) }
        }
        // Brackets go, unless they name another recording.
        var kept = ""
        var inside = ""
        var depth = 0
        for letter in text {
            if "([{".contains(letter) {
                depth += 1
            } else if ")]}".contains(letter) && depth > 0 {
                depth -= 1
                if depth == 0 {
                    if otherRecordings.contains(where: { inside.contains($0) }) { kept += " " + inside + " " }
                    inside = ""
                }
            } else if depth > 0 {
                inside.append(letter)
            } else {
                kept.append(letter)
            }
        }
        var rest = String(kept.drop(while: { $0.isWhitespace }))
        // A track number in front, as in "13. Name", "02 - Name" or "1- Name".
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber }).count
        if digits > 0 && digits <= 3 {
            let after = rest.dropFirst(digits)
            let trimmed = after.drop(while: { " .-)_".contains($0) })
            let marked = after.first.map { ".-)_".contains($0) } ?? false
            let spaced = after.first == " "
                && (after.drop(while: { $0.isWhitespace }).first.map { "-.".contains($0) } ?? false)
            if (marked || spaced) && !trimmed.isEmpty { rest = String(trimmed) }
        }
        // "Artist - Name": the artist's name is not part of the song's.
        let owner = fold(artist).trimmingCharacters(in: .whitespaces)
        if !owner.isEmpty, let dash = rest.range(of: " - ") {
            let left = rest[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = String(rest[dash.upperBound...])
            if (left == owner || left.contains(owner) || owner.contains(left))
                && !right.trimmingCharacters(in: .whitespaces).isEmpty {
                rest = right
            }
        }
        var words = rest.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
        let all = words.joined(separator: " ")
        // Take markers at the end: "name v2", "name final", "name version 2".
        while words.count > 1 {
            let last = words[words.count - 1]
            if isVersion(last) || takes.contains(last) || last == "version" {
                words.removeLast()
            } else if words.count > 2 && last.allSatisfy({ $0.isNumber })
                        && ["version", "ver", "v", "take"].contains(words[words.count - 2]) {
                words.removeLast(2)
            } else {
                break
            }
        }
        return words.isEmpty ? all : words.joined(separator: " ")
    }

    // "v2", "v13".
    private static func isVersion(_ word: String) -> Bool {
        word.count > 1 && word.hasPrefix("v") && word.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    // The first artist a credit names: "Yeat feat. Izaya" is Yeat, "A, B" is A, a duo "A & B" stays whole.
    private static func firstArtist(_ credit: String) -> String {
        let flat = String(credit.map { "()[]".contains($0) ? " " : $0 })
        var own = " " + fold(flat).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + " "
        for marker in [" feat. ", " feat ", " ft. ", " ft ", " featuring ", " with ", " w/ "] {
            if let found = own.range(of: marker) { own = String(own[..<found.lowerBound]) + " " }
        }
        // "Tyler, The Creator" is one name.
        own = own.replacingOccurrences(of: ", the ", with: " the ")
        for separator in [", ", ";", " / "] {
            own = own.components(separatedBy: separator)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { !$0.isEmpty }) ?? ""
        }
        return String(own.filter { letter in !letter.unicodeScalars.contains { $0.properties.generalCategory == .control } })
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }
}
