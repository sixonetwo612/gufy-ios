import Foundation

// A playlist that fills itself: the songs of the library that fit its rules.
// Rules that must always hold:
// - Pure: the same library, facts, `now` and calendar always give the same songs in the same order.
// - Ties in the sort are settled by library order, so the list never jumps about.
// - In a text or mood rule, " | " separates alternatives ("Nas | Mobb Deep"): "contains" and "is" fit when any
//   of them fits, the "not" tests when none does.
// - No rules = no songs (an unfinished playlist must not play the whole library).
// - A song without the fact a rule asks for (no year, no tempo, no mood) never fits that rule, `isNot` included.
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
    var unreadable: SmartJSON? = nil   // the saved JSON of a playlist a newer Gufy wrote; saved back as it is

    var needsNewerGufy: Bool { unreadable != nil }
}

// Saving and reading: a playlist with a rule (or order) this version does not know is kept whole.
extension SmartPlaylist {
    private enum CodingKeys: String, CodingKey { case id, name, match, rules, order, limit }

    init(from decoder: Decoder) throws {
        do {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            self.init(id: try box.decode(UUID.self, forKey: .id),
                      name: try box.decode(String.self, forKey: .name),
                      match: try box.decode(Match.self, forKey: .match),
                      rules: try box.decode([SmartRule].self, forKey: .rules),
                      order: try box.decode(Order.self, forKey: .order),
                      limit: try box.decodeIfPresent(Int.self, forKey: .limit))
        } catch {
            let raw = try SmartJSON(from: decoder)
            self.init(id: raw["id"]?.text.flatMap { UUID(uuidString: $0) } ?? UUID(),
                      name: raw["name"]?.text ?? "Smart playlist",
                      match: .all, rules: [], order: .library, limit: nil, unreadable: raw)
        }
    }

    func encode(to encoder: Encoder) throws {
        if let raw = unreadable { return try raw.encode(to: encoder) }
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encode(name, forKey: .name)
        try box.encode(match, forKey: .match)
        try box.encode(rules, forKey: .rules)
        try box.encode(order, forKey: .order)
        try box.encodeIfPresent(limit, forKey: .limit)
    }
}

// Any JSON value, so that what a newer version wrote survives a save.
indirect enum SmartJSON: Codable, Equatable, Sendable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([SmartJSON]), object([String: SmartJSON])

    var text: String? { if case .string(let s) = self { return s } else { return nil } }
    subscript(key: String) -> SmartJSON? { if case .object(let o) = self { return o[key] } else { return nil } }

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .null }
        else if let v = try? box.decode(Bool.self) { self = .bool(v) }
        else if let v = try? box.decode(Int.self) { self = .int(v) }
        else if let v = try? box.decode(Double.self) { self = .double(v) }
        else if let v = try? box.decode(String.self) { self = .string(v) }
        else if let v = try? box.decode([SmartJSON].self) { self = .array(v) }
        else { self = .object(try box.decode([String: SmartJSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .null: try box.encodeNil()
        case .bool(let v): try box.encode(v)
        case .int(let v): try box.encode(v)
        case .double(let v): try box.encode(v)
        case .string(let v): try box.encode(v)
        case .array(let v): try box.encode(v)
        case .object(let v): try box.encode(v)
        }
    }
}

// Text compares without case or accents. Numbers are whole; `between` includes both ends, in either order.
enum SmartRule: Codable, Equatable {
    static let likedAtLeast = 8.0     // the same as ListeningModel.likedAtLeast

    enum TextField: String, Codable, CaseIterable { case title, artist, album, genre }
    enum TextTest: String, Codable, CaseIterable { case contains, containsNot, exactly, exactlyNot }
    enum NumberField: String, Codable, CaseIterable { case year, plays, tempo, minutes }
    enum NumberTest: Codable, Equatable { case atLeast(Int), atMost(Int), between(Int, Int) }

    case text(TextField, TextTest, String)     // an empty text never fits
    case number(NumberField, NumberTest)
    case addedWithin(days: Int)                // addedAt 0 = unknown, never fits
    case playedWithin(days: Int)
    case notPlayedWithin(days: Int)            // never played fits
    case liked(Bool)                           // true: 4 stars and up, like the hearts; false: every other song, unrated too
    case mood(String)                          // Mood raw value, from SongTraits
    case downloaded(Bool)

    // The pieces of "Nas | Mobb Deep": trimmed, empty ones dropped.
    static func alternatives(_ text: String) -> [String] {
        text.components(separatedBy: " | ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

// What a rule may ask about a song that the Track itself does not say. Filled in by the app before evaluating.
struct SmartFacts: Sendable {
    var plays: [String: Int] = [:]             // by Track.key
    var lastPlayed: [String: Date] = [:]
    var traits: [String: SongTraits] = [:]
    var downloaded: Set<String> = []
    var likes: [String: Bool] = [:]            // hearts tapped since the library was read (else userRating counts)
}
