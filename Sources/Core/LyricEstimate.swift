import Foundation

// Guessing word times for a line that has none (Settings > Lyrics > Word highlight > "Always").
enum LyricEstimate {
    // Splits `text` into words (a run of non-spaces plus the spaces after it; leading spaces go on
    // the first word) and spreads them over 85% of the time from `start` to `end`, by letter count.
    // Example: ("ab cd", 10, 20) -> [(10, "ab "), (14.25, "cd")]. No words -> [].
    static func estimatedWords(text: String, start: Double, end: Double) -> [LyricWord] {
        var pieces: [String] = []
        var current = ""
        var inSpaces = true          // true while reading spaces (so a new word can start after them)
        for character in text {
            if character.isWhitespace {
                current.append(character)
                inSpaces = true
            } else {
                if inSpaces, current.contains(where: { !$0.isWhitespace }) {
                    pieces.append(current)
                    current = ""
                }
                current.append(character)
                inSpaces = false
            }
        }
        if current.contains(where: { !$0.isWhitespace }) { pieces.append(current) }
        if pieces.isEmpty { return [] }

        let counts = pieces.map { max(1, $0.filter { !$0.isWhitespace }.count) }
        let total = Double(counts.reduce(0, +))
        let span = max(0, end - start) * 0.85
        var before = 0
        var words: [LyricWord] = []
        for (index, piece) in pieces.enumerated() {
            words.append(LyricWord(time: start + span * Double(before) / total, text: piece))
            before += counts[index]
        }
        return words
    }
}

// Settings > Lyrics > Word highlight (key "lyrics.wordHighlight").
enum WordHighlight: String, CaseIterable, Identifiable {
    case timed      // only lyrics that carry word times (the default)
    case always     // also lines with no word times (words are estimated)
    case off

    static let key = "lyrics.wordHighlight"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .timed: return "Only timed lyrics"
        case .always: return "Always (estimate)"
        case .off: return "Off"
        }
    }
    static func resolve(_ raw: String?) -> WordHighlight {
        guard let raw = raw, let mode = WordHighlight(rawValue: raw) else { return .timed }
        return mode
    }
}
