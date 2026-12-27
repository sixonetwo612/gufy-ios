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
    // "chill | calm" reads "Chill or Calm".
    static func moodTitle(_ raw: String) -> String {
        let names = alternatives(raw).map { Mood(rawValue: $0)?.title ?? $0 }
        return names.isEmpty ? raw : names.joined(separator: " or ")
    }

    var words: String {
        switch self {
        case .text(let field, let test, let text):
            let pieces = SmartRule.alternatives(text)
            let quoted = (pieces.count > 1 ? pieces : [text]).map { "\u{201C}\($0)\u{201D}" }
            return "\(field.rawValue.capitalized) \(test.title) \(quoted.joined(separator: " or "))"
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
        case .liked(let yes): return yes ? "Liked" : "Not liked"
        case .mood(let raw): return "Mood: \(SmartRule.moodTitle(raw))"
        case .downloaded(let yes): return yes ? "Downloaded" : "Not downloaded"
        }
    }
}
