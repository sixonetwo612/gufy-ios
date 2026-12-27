import Foundation

// The rules of a smart playlist in plain words.
extension SmartPlaylist {
    var summary: String {
        if needsNewerGufy { return "Needs a newer Gufy" }
        if rules.isEmpty { return "No rules yet" }
        return rules.map { $0.words }.joined(separator: match == .all ? " · " : " or ")
    }
}

extension SmartPlaylist.Order {
    var title: String {
        switch self {
        case .library: return "Library order"
        case .title: return "Title"
        case .artist: return "Artist"
        case .newest: return "Newest added"
        case .mostPlayed: return "Most played"
        case .leastPlayed: return "Least played"
        case .recentlyPlayed: return "Recently played"
        case .tempo: return "Tempo, slow to fast"
        case .shuffleDaily: return "Shuffled, new every day"
        }
    }
}

extension SmartRule.TextTest {
    var title: String {
        switch self {
        case .contains: return "contains"
        case .containsNot: return "does not contain"
        case .exactly: return "is"
        case .exactlyNot: return "is not"
        }
    }
}

extension SmartRule.NumberField {
    var title: String {
        switch self {
        case .year: return "Year"
        case .plays: return "Times played"
        case .tempo: return "Tempo (beats a minute)"
        case .minutes: return "Length in minutes"
        }
    }
}

extension SmartRule {
    var words: String {
        switch self {
        case .text(let field, let test, let text):
            return "\(field.rawValue.capitalized) \(test.title) \u{201C}\(text)\u{201D}"
        case .number(let field, let test):
            let name = field == .tempo ? "Tempo" : field == .minutes ? "Minutes" : field.title
            switch test {
            case .atLeast(let n): return "\(name) at least \(n)"
            case .atMost(let n): return "\(name) at most \(n)"
            case .between(let a, let b): return "\(name) \(min(a, b)) to \(max(a, b))"
            }
        case .addedWithin(let days): return "Added in the last \(days) days"
        case .playedWithin(let days): return "Played in the last \(days) days"
        case .notPlayedWithin(let days): return "Not played in \(days) days"
        case .liked(let yes): return yes ? "Liked" : "Rated, not liked"
        case .mood(let raw): return "Mood: \(Mood(rawValue: raw)?.title ?? raw)"
        case .downloaded(let yes): return yes ? "Downloaded" : "Not downloaded"
        }
    }
}
