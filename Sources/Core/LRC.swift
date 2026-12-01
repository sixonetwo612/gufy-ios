import Foundation

// One line of a song's lyrics. `time` is the second it starts at (nil for plain lyrics).
struct LyricLine: Equatable, Codable {
    let time: Double?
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
    // - Word stamps inside a line (<00:12.00>) are dropped.
    static func parse(_ text: String) -> [LyricLine] {
        var found: [(time: Double, text: String)] = []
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
            for time in stamps { found.append((time, words)) }
        }

        // Stable sort: equal times keep their order in the file.
        let ordered = found.enumerated().sorted { a, b in
            a.element.time != b.element.time ? a.element.time < b.element.time : a.offset < b.offset
        }
        return ordered.map { LyricLine(time: max(0, $0.element.time - offsetSeconds), text: $0.element.text) }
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

    // MARK: small readers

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
