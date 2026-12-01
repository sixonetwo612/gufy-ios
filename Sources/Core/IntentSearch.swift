import Foundation

// Finds library items by a spoken or typed name, for Siri and Shortcuts.
enum IntentSearch {
    // Lower-case, no accents, punctuation removed (not replaced), runs of spaces made one,
    // trimmed, and a leading "the " dropped.
    // "  The Beatles " -> "beatles", "Beyoncé" -> "beyonce", "AC/DC" -> "acdc",
    // "Guns N' Roses" -> "guns n roses", "Sgt. Pepper's" -> "sgt peppers", "The" -> "the".
    static func normalize(_ text: String) -> String {
        return text // TODO(builder-intents)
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
        return [] // TODO(builder-intents)
    }
}
