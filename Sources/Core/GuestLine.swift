import Foundation

// The small "feat. <guest>" line shown under a song on an album page.
// It takes the song's full artist credit, removes the album artist and keeps only the guests.
enum GuestLine {
    // songArtist: the song's own credit, e.g. "Main Artist & Guest" (may be empty).
    // albumArtist: the album's artist. title: the song title.
    // Returns "feat. Guest", or "" when there is nothing to add.
    static func text(songArtist: String, albumArtist: String, title: String) -> String {
        let credit = songArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        if credit.isEmpty { return "" }

        let song = split(credit)
        let album = split(albumArtist).names.map(fold)
        let songKeys = song.names.map(fold)

        // Find the album artist's names as one run inside the song's names.
        guard let start = findRun(album, in: songKeys) else {
            // The album artist is not credited: show the credit as it is.
            return credit
        }

        // Keep every other name, joined the way the credit joined them.
        var guests = ""
        var count = 0
        var guestKeys: [String] = []
        for index in song.names.indices where index < start || index >= start + album.count {
            if count > 0 { guests += song.separators[index - 1] }
            guests += song.names[index]
            guestKeys.append(songKeys[index])
            count += 1
        }
        if guests.isEmpty { return "" }

        // The title may already say "(feat. ...)": then do not repeat it.
        if let said = featPart(of: fold(title)),
           guestKeys.allSatisfy({ said.contains($0) }) {
            return ""
        }
        return "feat. " + guests
    }

    // Lower case, no accents, trimmed: used only to compare names.
    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Where `run` appears as a whole stretch of `names`, or nil.
    private static func findRun(_ run: [String], in names: [String]) -> Int? {
        if run.isEmpty || run.count > names.count { return nil }
        for start in 0...(names.count - run.count) where Array(names[start..<(start + run.count)]) == run {
            return start
        }
        return nil
    }

    // The text after "feat." / "ft." / "featuring" in a (folded) title, if there is one.
    private static func featPart(of title: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:\bfeat\.?|\bft\.?|\bfeaturing)\s+(.*)"#) else { return nil }
        let whole = NSRange(title.startIndex..., in: title)
        guard let match = regex.firstMatch(in: title, range: whole),
              let range = Range(match.range(at: 1), in: title) else { return nil }
        return String(title[range])
    }

    // Cuts a credit into single names. separators[i] sits between names[i] and names[i + 1]:
    // " & " when the credit used "&", otherwise ", ".
    private static func split(_ text: String) -> (names: [String], separators: [String]) {
        var credit = text
        // "(feat. Guest)" becomes plain "feat. Guest".
        if let paren = try? NSRegularExpression(pattern: #"[\(\[]\s*((?:feat|ft)\.?|featuring)\s+([^\)\]]*)[\)\]]"#) {
            credit = paren.stringByReplacingMatches(in: credit, range: NSRange(credit.startIndex..., in: credit),
                                                    withTemplate: " $1 $2 ")
        }
        let pattern = #"\s+(?:feat\.?|ft\.?|featuring)\s+|\s*[,;]\s*|\s+/\s+|\s+&\s+|\s+x\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return ([credit], [])
        }
        let whole = NSRange(credit.startIndex..., in: credit)
        var names: [String] = []
        var separators: [String] = []
        var last = credit.startIndex
        for match in regex.matches(in: credit, range: whole) {
            guard let range = Range(match.range, in: credit) else { continue }
            names.append(String(credit[last..<range.lowerBound]))
            separators.append(credit[range].contains("&") ? " & " : ", ")
            last = range.upperBound
        }
        names.append(String(credit[last...]))
        // Drop empty names (and the separator that went with them).
        var cleanNames: [String] = []
        var cleanSeparators: [String] = []
        for (index, name) in names.enumerated() {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if !cleanNames.isEmpty { cleanSeparators.append(separators[index - 1]) }
            cleanNames.append(trimmed)
        }
        return (cleanNames, cleanSeparators)
    }
}
