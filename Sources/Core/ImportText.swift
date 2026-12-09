import Foundation

// Batch 9b (L1): small text helpers for playlist and history import. Pure, no I/O.
// Examples are pinned in Tests/ImportTextTests.swift.
enum ImportText {
    /// Drops a leading list number: digits followed by "." or ")" (and the spaces after), after trimming.
    /// Digits not followed by "." or ")" stay. "1. Yeat - Cmon" -> "Yeat - Cmon", "02) X" -> "X", "2 Rich" -> "2 Rich".
    static func stripListNumber(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        var i = 0
        while i < chars.count, chars[i].isASCII, chars[i].isNumber { i += 1 }
        // Needs at least one digit, then "." or ")".
        guard i > 0, i < chars.count, chars[i] == "." || chars[i] == ")" else { return trimmed }
        i += 1
        while i < chars.count, chars[i] == " " || chars[i] == "\t" { i += 1 }
        return String(chars[i...])
    }

    /// One pasted line or M3U name as (artist, title). Trims, drops a list number (stripListNumber), skips empty
    /// lines and lines starting with "#" (nil). Splits on the FIRST " - ", else the first " – " (en dash), else
    /// the first " — " (em dash); both parts trimmed. No separator: artist "" and the whole line is the title.
    static func splitLine(_ line: String) -> (artist: String, title: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("#") { return nil }
        let text = stripListNumber(trimmed).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        // The first " - " wins, then " – ", then " — ".
        for separator in [" - ", " \u{2013} ", " \u{2014} "] {
            if let range = text.range(of: separator) {
                let artist = text[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                let title = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                return (artist, title)
            }
        }
        return ("", text)
    }

    /// A length cell as seconds. "m:ss" and "h:mm:ss" read as times; a plain number is milliseconds when
    /// `headingSaysMs` or when it is over 10000, else seconds. Empty, unreadable, zero or negative: nil.
    static func seconds(_ text: String, headingSaysMs: Bool) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        var result: Double
        if value.contains(":") {
            // "m:ss" or "h:mm:ss"
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2 || parts.count == 3 else { return nil }
            var total = 0.0
            for part in parts {
                guard let number = Double(part), number.isFinite, number >= 0 else { return nil }
                total = total * 60 + number
            }
            result = total
        } else {
            guard let number = Double(value), number.isFinite else { return nil }
            result = number
            if headingSaysMs || number > 10000 { result = number / 1000 }
        }
        return result > 0 ? result : nil
    }

    /// The names in an artist credit. Splits on "," ";" "&" "/" anywhere and on the whole words (any case)
    /// "feat." "feat" "ft." "ft" "with" "and" "x"; parts trimmed, empty parts dropped.
    /// "Travis Scott feat. Drake" -> ["Travis Scott", "Drake"]; "Xzibit" -> ["Xzibit"].
    static func names(_ credit: String) -> [String] {
        let wordSeparators: Set<String> = ["feat.", "feat", "ft.", "ft", "with", "and", "x"]
        var result: [String] = []
        var words: [String] = []
        func flush() {
            if !words.isEmpty { result.append(words.joined(separator: " ")) }
            words = []
        }
        // First cut on the separator characters, then on the separator words.
        let segments = credit.split(omittingEmptySubsequences: false) { ",;&/".contains($0) }
        for segment in segments {
            for word in segment.split(whereSeparator: { $0.isWhitespace }) {
                if wordSeparators.contains(word.lowercased()) { flush() } else { words.append(String(word)) }
            }
            flush()
        }
        return result
    }
}
