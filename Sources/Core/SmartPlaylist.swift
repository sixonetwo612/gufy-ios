import Foundation

// A playlist that fills itself: the songs of the library that fit its rules.
// Rules that must always hold:
// - Pure: the same library, facts, `now` and calendar always give the same songs in the same order.
// - Ties in the sort are settled by library order, so the list never jumps about.
// - No rules = no songs (an unfinished playlist must not play the whole library).
// - A song without the fact a rule asks for (no year, no tempo, no rating) never fits that rule, `isNot` included.
// - Reading saved data never throws away the whole list because of one rule from a newer version:
//   the playlist with the unknown rule is kept as it was written and shown as "Needs a newer Gufy", with no songs.
struct SmartPlaylist: Codable, Equatable, Identifiable {
    enum Match: String, Codable, CaseIterable { case all, any }
    enum Order: String, Codable, CaseIterable { case library, title, artist, newest, mostPlayed, leastPlayed, recentlyPlayed, tempo, shuffleDaily }

    var id: UUID
    var name: String
    var match: Match
    var rules: [SmartRule]
    var order: Order
    var limit: Int?        // nil = no limit; else 1...500, applied after the sort
}

// Text compares without case or accents. Numbers are whole; `between` includes both ends, in either order.
enum SmartRule: Codable, Equatable {
    enum TextField: String, Codable, CaseIterable { case title, artist, album, genre }
    enum TextTest: String, Codable, CaseIterable { case contains, containsNot, exactly, exactlyNot }
    enum NumberField: String, Codable, CaseIterable { case year, plays, tempo, minutes }
    enum NumberTest: Codable, Equatable { case atLeast(Int), atMost(Int), between(Int, Int) }

    case text(TextField, TextTest, String)     // an empty text never fits
    case number(NumberField, NumberTest)
    case addedWithin(days: Int)                // addedAt 0 = unknown, never fits
    case playedWithin(days: Int)
    case notPlayedWithin(days: Int)            // never played fits
    case liked(Bool)                           // userRating 10
    case mood(String)                          // Mood raw value, from SongTraits
    case downloaded(Bool)
}

// What a rule may ask about a song that the Track itself does not say. Filled in by the app before evaluating.
struct SmartFacts: Sendable {
    var plays: [String: Int] = [:]             // by Track.key
    var lastPlayed: [String: Date] = [:]
    var traits: [String: SongTraits] = [:]
    var downloaded: Set<String> = []
}
