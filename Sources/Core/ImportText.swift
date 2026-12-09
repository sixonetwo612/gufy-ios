import Foundation

// Batch 9b (L1): small text helpers for playlist and history import. Pure, no I/O.
// Examples are pinned in Tests/ImportTextTests.swift.
enum ImportText {
    /// Drops a leading list number: digits followed by "." or ")" (and the spaces after), after trimming.
    /// Digits not followed by "." or ")" stay. "1. Yeat - Cmon" -> "Yeat - Cmon", "02) X" -> "X", "2 Rich" -> "2 Rich".
    static func stripListNumber(_ line: String) -> String {
        return line // TODO(L1)
    }

    /// One pasted line or M3U name as (artist, title). Trims, drops a list number (stripListNumber), skips empty
    /// lines and lines starting with "#" (nil). Splits on the FIRST " - ", else the first " – " (en dash), else
    /// the first " — " (em dash); both parts trimmed. No separator: artist "" and the whole line is the title.
    static func splitLine(_ line: String) -> (artist: String, title: String)? {
        return nil // TODO(L1)
    }

    /// A length cell as seconds. "m:ss" and "h:mm:ss" read as times; a plain number is milliseconds when
    /// `headingSaysMs` or when it is over 10000, else seconds. Empty, unreadable, zero or negative: nil.
    static func seconds(_ text: String, headingSaysMs: Bool) -> Double? {
        return nil // TODO(L1)
    }

    /// The names in an artist credit. Splits on "," ";" "&" "/" anywhere and on the whole words (any case)
    /// "feat." "feat" "ft." "ft" "with" "and" "x"; parts trimmed, empty parts dropped.
    /// "Travis Scott feat. Drake" -> ["Travis Scott", "Drake"]; "Xzibit" -> ["Xzibit"].
    static func names(_ credit: String) -> [String] {
        return [] // TODO(L1)
    }
}
