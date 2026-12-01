import Foundation

// Finds library items by a spoken or typed name, for Siri and Shortcuts.
enum IntentSearch {
    // Lower-case, no accents, punctuation removed (not replaced), runs of spaces made one,
    // trimmed, and a leading "the " dropped.
    // "  The Beatles " -> "beatles", "Beyoncé" -> "beyonce", "AC/DC" -> "acdc",
    // "Guns N' Roses" -> "guns n roses", "Sgt. Pepper's" -> "sgt peppers", "The" -> "the".
    static func normalize(_ text: String) -> String {
        // Lower-case and drop accents first.
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        // Keep letters, digits and spaces; drop everything else (so "AC/DC" becomes "acdc").
        var kept = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                kept.unicodeScalars.append(scalar)
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                kept.append(" ")
            }
        }
        // One space between words, none at the ends.
        var result = kept.split(separator: " ").joined(separator: " ")
        // A leading "the " goes ("the" alone stays).
        if result.hasPrefix("the ") { result = String(result.dropFirst(4)) }
        return result
    }

    // The items whose name matches `query`, best first, at most `limit`.
    // Both sides are normalized. Tiers, best first:
    //   0 exact, 1 name starts with the query, 2 a later word of the name starts with the query,
    //   3 the name contains the query, 4 every query word is in the name as a word prefix, any order.
    // No tier: left out. Within a tier: shorter normalized name first, then the input order.
    // An empty (after normalizing) query gives [].
    // ["Abbey Road", "The Road", "Road to Nowhere", "Crossroads", "Back to the Road"], "road"
    //   -> ["The Road", "Road to Nowhere", "Abbey Road", "Back to the Road", "Crossroads"]
    static func rank<T>(_ items: [T], query: String, limit: Int, name: (T) -> String) -> [T] {
        let q = normalize(query)
        guard !q.isEmpty, limit > 0 else { return [] }
        let queryWords = q.split(separator: " ").map(String.init)
        var found: [(tier: Int, length: Int, index: Int)] = []
        for (index, item) in items.enumerated() {
            let n = normalize(name(item))
            let words = n.split(separator: " ")
            let tier: Int
            if n == q {
                tier = 0
            } else if n.hasPrefix(q) {
                tier = 1
            } else if n.contains(" " + q) {
                tier = 2
            } else if n.contains(q) {
                tier = 3
            } else if queryWords.allSatisfy({ w in words.contains(where: { $0.hasPrefix(w) }) }) {
                tier = 4
            } else {
                continue
            }
            found.append((tier, n.count, index))
        }
        // Best tier first, then shorter name, then the original order.
        found.sort { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            if a.length != b.length { return a.length < b.length }
            return a.index < b.index
        }
        return found.prefix(limit).map { items[$0.index] }
    }
}
