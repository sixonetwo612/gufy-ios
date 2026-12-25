import Foundation

// The words in the Case album's booklet: the era story in paragraphs and the song credits.
// Pure; pinned by BookletTextTests.

/// One song's credit line in the booklet.
struct BookletCredit: Equatable, Identifiable {
    /// Track.key.
    var id: String
    /// The title without its version mark.
    var song: String
    /// "feat. Guest, prod. Chris Lucci"
    var line: String
}

enum BookletText {
    /// The story split at line breaks; each part trimmed, empty ones dropped. "A.\n\n B. " -> ["A.", "B."]; "" -> [].
    static func paragraphs(_ story: String) -> [String] {
        story.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The producers a tracker title names: what stands after "(prod." (any case) up to the next ")" or the end,
    /// trimmed; nil when there is none. "Grind\n(prod. Chris Lucci)" -> "Chris Lucci"; "Woah (Prod. A & B" -> "A & B";
    /// "Grind" -> nil; "Grind (prod. )" -> nil.
    static func producers(in title: String) -> String? {
        guard let mark = title.range(of: "(prod.", options: .caseInsensitive) else { return nil }
        let rest = title[mark.upperBound...].prefix { $0 != ")" }
        let names = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return names.isEmpty ? nil : names
    }

    /// The credits, in album order, only for songs with something to say: the guests (GuestLine) and the producers
    /// the tracker era names for a song with the same title words (TrackerMatch.plainWords).
    /// Example: album artist "Yeat", song "Grind [V2]" by "Yeat & Drake", tracker "Grind\n(prod. Chris Lucci)"
    /// -> song "Grind", line "feat. Drake, prod. Chris Lucci". No guest and no producer -> left out.
    static func credits(tracks: [Track], albumArtist: String, eraSongs: [TrackerSong]) -> [BookletCredit] {
        var producersByTitle: [[String]: String] = [:]
        for song in eraSongs {
            let words = TrackerMatch.plainWords(song.title)
            guard !words.isEmpty, producersByTitle[words] == nil, let names = producers(in: song.title) else { continue }
            producersByTitle[words] = names
        }
        return tracks.compactMap { track in
            var parts: [String] = []
            let guests = GuestLine.text(songArtist: track.trackArtist, albumArtist: albumArtist, title: track.title)
            if !guests.isEmpty { parts.append(guests) }
            if let names = producersByTitle[TrackerMatch.plainWords(track.title)] { parts.append("prod. \(names)") }
            guard !parts.isEmpty else { return nil }
            return BookletCredit(id: track.key, song: SkinText.splitVersion(track.title).title,
                                 line: parts.joined(separator: ", "))
        }
    }
}
