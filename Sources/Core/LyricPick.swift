import Foundation

// Which lyric lines are picked for a share card. Pure rules, no screen code.
struct LyricPick: Equatable {
    static let limit = 5

    private(set) var picked: Set<Int> = []

    init() {}

    // Starts with the line playing now picked (timed lyrics only; nil for plain lyrics).
    init(lines: [LyricLine], current: Int?) {
        if let current = current, LyricPick.canPick(lines, current) { picked = [current] }
    }

    // A line can be picked when it exists and has words.
    static func canPick(_ lines: [LyricLine], _ index: Int) -> Bool {
        guard lines.indices.contains(index) else { return false }
        return !lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func isPicked(_ index: Int) -> Bool { picked.contains(index) }

    var isFull: Bool { picked.count >= LyricPick.limit }

    // Picks or un-picks a line. Returns false when nothing changed (blank line, or five already picked).
    @discardableResult
    mutating func toggle(_ index: Int, in lines: [LyricLine]) -> Bool {
        if picked.contains(index) {
            picked.remove(index)
            return true
        }
        guard LyricPick.canPick(lines, index), !isFull else { return false }
        picked.insert(index)
        return true
    }

    // The picked lines' text, always in song order.
    func texts(in lines: [LyricLine]) -> [String] {
        return picked.sorted().compactMap { index in
            guard LyricPick.canPick(lines, index) else { return nil }
            return lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

// A safe, readable file name for a shared picture (no folder marks, emoji or odd characters).
enum ShareFileName {
    static let maxPart = 40
    static let fallback = "Gufy song"

    // "Title - Artist" without an ending. Letters, digits, spaces, "-" and "_" only.
    static func make(title: String, artist: String) -> String {
        let t = clean(title)
        let a = clean(artist)
        switch (t.isEmpty, a.isEmpty) {
        case (true, true): return fallback
        case (false, true): return t
        case (true, false): return a
        default: return t + " - " + a
        }
    }

    private static func clean(_ text: String) -> String {
        var kept = ""
        for ch in text {
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" { kept.append(ch) } else { kept.append(" ") }
        }
        // Squeeze runs of spaces, trim, then cut to the limit.
        let words = kept.split(separator: " ").map(String.init)
        var result = words.joined(separator: " ")
        if result.count > maxPart { result = String(result.prefix(maxPart)) }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " -_"))
    }
}
