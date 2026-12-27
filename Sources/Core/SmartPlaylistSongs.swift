import Foundation

// Which songs a smart playlist holds (the rules are written at the top of SmartPlaylist.swift).
extension SmartPlaylist {
    static let maxLimit = 500

    func songs(in tracks: [Track], facts: SmartFacts, now: Date, calendar: Calendar) -> [Track] {
        guard !needsNewerGufy, !rules.isEmpty else { return [] }
        // Each rule is prepared once (text folded, dates worked out), then asked about every song.
        let tests = rules.map { $0.test(facts: facts, now: now, calendar: calendar) }
        let found = tracks.filter { track in
            match == .all ? tests.allSatisfy { $0(track) } : tests.contains { $0(track) }
        }
        let sorted = sort(found, facts: facts, now: now, calendar: calendar)
        guard let limit = limit else { return sorted }
        return Array(sorted.prefix(min(max(limit, 1), Self.maxLimit)))
    }

    private func sort(_ found: [Track], facts: SmartFacts, now: Date, calendar: Calendar) -> [Track] {
        switch order {
        case .library: return found
        case .title: return Self.ordered(found) { LibraryIndex.fold($0.title) }
        case .artist: return Self.ordered(found) { LibraryIndex.fold($0.shownArtist) }
        case .newest: return Self.ordered(found) { -$0.addedAt }
        case .mostPlayed: return Self.ordered(found) { -Self.plays($0, facts) }
        case .leastPlayed: return Self.ordered(found) { Self.plays($0, facts) }
        case .recentlyPlayed:
            return Self.ordered(found) { Self.lastPlayed($0, facts).map { -$0.timeIntervalSince1970 } ?? .infinity }
        case .tempo: return Self.ordered(found) { facts.traits[$0.key]?.bpm ?? .infinity }
        case .shuffleDaily:
            // The same all day, another order tomorrow (Swift's own hashing changes at every launch).
            let day = calendar.dateComponents([.year, .month, .day], from: now)
            let seed = Self.hash("\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0) \(id.uuidString) ")
            return Self.ordered(found) { Self.scramble(Self.hash($0.key, from: seed)) }
        }
    }

    // Smallest key first; equal keys stay in library order. Each key is worked out once.
    private static func ordered<Key: Comparable>(_ tracks: [Track], by key: (Track) -> Key) -> [Track] {
        let keys = tracks.map(key)
        let places = tracks.indices.sorted { a, b in keys[a] != keys[b] ? keys[a] < keys[b] : a < b }
        return places.map { tracks[$0] }
    }

    // Plex's count or ours, whichever is higher. A song never played has 0.
    static func plays(_ track: Track, _ facts: SmartFacts) -> Int {
        max(track.viewCount ?? 0, facts.plays[track.key] ?? 0)
    }

    // The later of Plex's date (plays in any Plex app) and ours. nil when neither knows a play.
    static func lastPlayed(_ track: Track, _ facts: SmartFacts) -> Date? {
        let ours = facts.lastPlayed[track.key]
        guard let seconds = track.lastViewedAt, seconds > 0 else { return ours }
        let plex = Date(timeIntervalSince1970: Double(seconds))
        return ours.map { max($0, plex) } ?? plex
    }

    private static func hash(_ text: String, from start: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 {
        text.utf8.reduce(start) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }

    private static func scramble(_ value: UInt64) -> UInt64 {
        var x = value
        x = (x ^ (x >> 30)) &* 0xbf58_476d_1ce4_e5b9
        x = (x ^ (x >> 27)) &* 0x94d0_49bb_1331_11eb
        return x ^ (x >> 31)
    }
}

private extension SmartRule {
    func test(facts: SmartFacts, now: Date, calendar: Calendar) -> (Track) -> Bool {
        func daysAgo(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: -max(days, 0), to: now) ?? now
        }
        switch self {
        case .text(let field, let test, let text):
            let wanted = SmartRule.alternatives(text).map { LibraryIndex.fold($0) }
            if wanted.isEmpty { return { _ in false } }
            let whole = test == .exactly || test == .exactlyNot
            let not = test == .containsNot || test == .exactlyNot
            func fits(_ value: String) -> Bool {
                let folded = LibraryIndex.fold(value)
                return wanted.contains { whole ? folded == $0 : folded.contains($0) }
            }
            return { track in
                let first: String
                var second = ""
                switch field {
                case .title: first = track.title
                // The album's artist or the song's own artist may match.
                case .artist: first = track.artist; second = track.trackArtist
                case .album: first = track.album
                case .genre: first = track.genre
                }
                if first.isEmpty && second.isEmpty { return false }
                let found = (!first.isEmpty && fits(first)) || (!second.isEmpty && fits(second))
                return found != not
            }
        case .number(let field, let test):
            return { track in
                let value: Int?
                switch field {
                case .year: value = track.year.flatMap { $0 > 0 ? $0 : nil }
                case .plays: value = SmartPlaylist.plays(track, facts)
                case .tempo: value = facts.traits[track.key]?.bpm.flatMap { $0 > 0 && $0 < 10_000 ? Int($0.rounded()) : nil }
                // Whole minutes: a 3:59 song is 3.
                case .minutes: value = track.durationMs.flatMap { $0 > 0 ? $0 / 60_000 : nil }
                }
                guard let value = value else { return false }
                switch test {
                case .atLeast(let low): return value >= low
                case .atMost(let high): return value <= high
                case .between(let a, let b): return value >= min(a, b) && value <= max(a, b)
                }
            }
        case .addedWithin(let days):
            let cutoff = daysAgo(days).timeIntervalSince1970
            return { $0.addedAt > 0 && Double($0.addedAt) >= cutoff }
        case .playedWithin(let days):
            let cutoff = daysAgo(days)
            return { track in SmartPlaylist.lastPlayed(track, facts).map { $0 >= cutoff } ?? false }
        case .notPlayedWithin(let days):
            let cutoff = daysAgo(days)
            return { track in SmartPlaylist.lastPlayed(track, facts).map { $0 < cutoff } ?? true }
        case .liked(let wanted):
            return { track in
                // A heart just tapped or removed wins over what the library said.
                let liked = facts.likes[track.key] ?? ((track.userRating ?? 0) >= SmartRule.likedAtLeast)
                return liked == wanted
            }
        case .mood(let raw):
            let wanted = SmartRule.alternatives(raw)
            return { track in facts.traits[track.key].map { wanted.contains(Mood.of($0).rawValue) } ?? false }
        case .downloaded(let wanted):
            return { facts.downloaded.contains($0.key) == wanted }
        }
    }
}
