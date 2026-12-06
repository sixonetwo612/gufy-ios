import Foundation

// One line of a song's lyrics. `time` is the second it starts at (nil for plain lyrics).
// `words` is the line split at its word stamps (enhanced LRC "<mm:ss.xx>"), nil when the line has none.
// Rule: when `words` is not nil, `words.map(\.text).joined() == text`, every word has text that is
// not only spaces, and the word times never go down and are >= the line's `time`.
struct LyricLine: Equatable, Codable {
    let time: Double?
    let text: String
    var words: [LyricWord]? = nil
}

// One timed word (or piece of a word: "Hel" "lo ") of a line. `text` keeps the spaces after it, so the
// words of a line joined together give the line's text.
struct LyricWord: Equatable, Codable {
    let time: Double
    let text: String
}

// Reading lyrics text: timed ".lrc" files and plain text. Pure functions, no I/O.
enum LRC {
    // Timed lyrics from LRC text, sorted by time.
    // - A line may start with several stamps ("[00:10.00][01:20.50]Chorus"): it gives one line per stamp.
    // - A stamp is [mm:ss], [mm:ss.x], [mm:ss.xx] (hundredths) or [mm:ss.xxx] (thousandths).
    // - "[offset:+500]" shifts every line earlier by 500 ms (negative: later), as the LRC format says.
    // - Other tags like [ar:Artist] or [ti:Title] are ignored; so are lines with no stamp.
    // - A stamped line with no words is kept as an empty line (a pause in the song).
    // - Word stamps inside a line (<00:12.00>) are taken out of `text` and kept in `words`:
    //   "[00:10.00]<00:10.00>Hel<00:10.40>lo <00:10.80>world" -> text "Hello world",
    //   words [(10.0, "Hel"), (10.4, "lo "), (10.8, "world")]. Words before the first word stamp start
    //   at the line's time. A piece that is only spaces joins the word before it (or is dropped at the
    //   start). A word stamp earlier than the word before it (or the line) is moved up to it. An end
    //   stamp with nothing after it is dropped. The offset moves word times too. For a line with
    //   several line stamps, the word times move with each copy (relative to the first stamp).
    static func parse(_ text: String) -> [LyricLine] {
        var found: [(time: Double, text: String, words: [LyricWord]?)] = []
        var offsetSeconds = 0.0

        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var stamps: [Double] = []
            // Read the tags at the start of the line.
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let inside = rest[rest.index(after: rest.startIndex)..<close]
                if let seconds = stamp(inside) {
                    stamps.append(seconds)
                } else if let value = offsetValue(inside) {
                    offsetSeconds = value
                } else if !isMetadataTag(inside) {
                    break      // "[Chorus]" style text: leave it as words
                }
                rest = rest[rest.index(after: close)...]
            }
            if stamps.isEmpty { continue }
            let words = stripWordStamps(String(rest)).trimmingCharacters(in: .whitespaces)
            let timed = wordTimes(String(rest), lineTime: stamps[0])
            for time in stamps {
                let shifted = timed?.map { LyricWord(time: $0.time + (time - stamps[0]), text: $0.text) }
                found.append((time, words, shifted))
            }
        }

        // Stable sort: equal times keep their order in the file.
        let ordered = found.enumerated().sorted { a, b in
            a.element.time != b.element.time ? a.element.time < b.element.time : a.offset < b.offset
        }
        return ordered.map { item in
            LyricLine(time: max(0, item.element.time - offsetSeconds), text: item.element.text,
                      words: item.element.words?.map { LyricWord(time: max(0, $0.time - offsetSeconds), text: $0.text) })
        }
    }

    // Plain lyrics: one entry per line, trailing blank lines dropped, runs of blank lines kept as one blank.
    static func plain(_ text: String) -> [LyricLine] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricLine] = []
        for piece in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty, lines.last?.text.isEmpty ?? true { continue }
            lines.append(LyricLine(time: nil, text: trimmed))
        }
        while lines.last?.text.isEmpty == true { lines.removeLast() }
        return lines
    }

    // The line that is current at `seconds`: the last line that started at or before it.
    // nil before the first line. Binary search, so it is cheap to call often.
    static func currentIndex(times: [Double], at seconds: Double) -> Int? {
        var low = 0
        var high = times.count      // search in low..<high for the first time greater than `seconds`
        while low < high {
            let middle = (low + high) / 2
            if times[middle] <= seconds { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    // The word being sung at `seconds` (the last word that started at or before it); nil before the first.
    static func currentWord(_ words: [LyricWord], at seconds: Double) -> Int? {
        currentIndex(times: words.map(\.time), at: seconds)
    }

    // How far through word `index` the song is at `seconds`, 0...1. The word ends where the next word
    // starts, or at `lineEnd` for the last word. Before the word: 0; after its end: 1; a word with no
    // length (end <= start): 1 once started. Example: words at 10 and 12, lineEnd 15: (0, 11) -> 0.5,
    // (1, 13.5) -> 0.5, (1, 20) -> 1, (0, 9) -> 0.
    static func wordProgress(_ words: [LyricWord], index: Int, lineEnd: Double, at seconds: Double) -> Double {
        guard words.indices.contains(index) else { return 0 }
        let start = words[index].time
        let end = index + 1 < words.count ? words[index + 1].time : lineEnd
        if seconds < start { return 0 }
        if end <= start { return 1 }
        return min(1, max(0, (seconds - start) / (end - start)))
    }

    // MARK: small readers

    // Splits the words of a line at its word stamps (see `parse`). nil when it has no word stamp.
    static func wordTimes(_ rest: String, lineTime: Double) -> [LyricWord]? {
        guard rest.contains("<") else { return nil }
        var pieces: [(time: Double?, text: String)] = [(nil, "")]
        var sawStamp = false
        var index = rest.startIndex
        while index < rest.endIndex {
            if rest[index] == "<", let close = rest[index...].firstIndex(of: ">"),
               let seconds = stamp(rest[rest.index(after: index)..<close]) {
                sawStamp = true
                pieces.append((seconds, ""))
                index = rest.index(after: close)
                continue
            }
            pieces[pieces.count - 1].text.append(rest[index])
            index = rest.index(after: index)
        }
        guard sawStamp else { return nil }

        var words: [LyricWord] = []
        var previous = lineTime
        for piece in pieces {
            let time = max(piece.time ?? lineTime, previous)
            previous = time
            if piece.text.allSatisfy(isSpace) {
                if let last = words.popLast() { words.append(LyricWord(time: last.time, text: last.text + piece.text)) }
                continue
            }
            words.append(LyricWord(time: time, text: piece.text))
        }
        guard !words.isEmpty else { return nil }
        let first = words[0]
        words[0] = LyricWord(time: first.time, text: String(first.text.drop(while: isSpace)))
        let last = words[words.count - 1]
        var lastText = last.text           // trailing spaces only: the spaces before it belong to the line
        while let c = lastText.last, isSpace(c) { lastText.removeLast() }
        words[words.count - 1] = LyricWord(time: last.time, text: lastText)
        return words
    }

    // "01:23.45" -> 83.45. nil when it is not a time stamp.
    static func stamp(_ inside: Substring) -> Double? {
        let parts = inside.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let secondParts = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard secondParts.count <= 2, let whole = Int(secondParts[0]), whole >= 0,
              secondParts[0].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        var fraction = 0.0
        if secondParts.count == 2 {
            let digits = secondParts[1]
            guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Double("0." + digits) else { return nil }
            fraction = value
        }
        return Double(minutes) * 60 + Double(whole) + fraction
    }

    // A space as `trimmingCharacters(in: .whitespaces)` sees it.
    private static func isSpace(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { CharacterSet.whitespaces.contains($0) }
    }

    // "offset:+500" -> 0.5 seconds.
    private static func offsetValue(_ inside: Substring) -> Double? {
        let lower = inside.lowercased()
        guard lower.hasPrefix("offset:") else { return nil }
        let number = lower.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)
        guard let ms = Double(number.hasPrefix("+") ? String(number.dropFirst()) : number) else { return nil }
        return ms / 1000
    }

    // [ar:..] [ti:..] [al:..] [by:..] [au:..] [length:..] [re:..] [ve:..] and friends: a word, a colon, anything.
    private static func isMetadataTag(_ inside: Substring) -> Bool {
        guard let colon = inside.firstIndex(of: ":") else { return false }
        let name = inside[inside.startIndex..<colon]
        return !name.isEmpty && name.allSatisfy { $0.isLetter }
    }

    // Removes "<00:12.00>" pieces.
    private static func stripWordStamps(_ text: String) -> String {
        guard text.contains("<") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "<", let close = text[index...].firstIndex(of: ">"),
               stamp(text[text.index(after: index)..<close]) != nil {
                index = text.index(after: close)
                continue
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }
}
