import Foundation

// "Release radar" (after the desktop's radar.rs and musicbrainz.rs): new and upcoming albums, EPs and singles
// from the artists played most that are not in the library. Pure rules only: no network and no screen here
// (Tests/ReleaseRadarTests.swift). The fetching is in ReleaseRadarClient.swift.

// An artist who is watched. `key` is the plain form of the name, used to compare and remember.
struct RadarArtist: Equatable, Sendable {
    let key: String
    let name: String
}

// One release group of an artist, as MusicBrainz lists it. `date` is "2026", "2026-11" or "2026-11-12".
struct RadarRelease: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let kind: String      // Album, EP or Single
    let date: String
}

// One card on the Home shelf.
struct RadarCard: Equatable, Identifiable, Sendable {
    let id: String        // the release group's id
    let artist: String
    let title: String
    let kind: String
    let when: String      // "Out 12 Jan", "3 days ago"
}

// What is kept on disk between rounds.
struct RadarState: Codable, Equatable, Sendable {
    struct Known: Codable, Equatable, Sendable {
        var id: String?        // nil: MusicBrainz has no artist of that name
        var at: Double
    }
    struct Fetched: Codable, Equatable, Sendable {
        var at: Double
        var releases: [RadarRelease]
    }
    var ids: [String: Known] = [:]
    var fetched: [String: Fetched] = [:]
    var roundDoneAt: Double?
    var blockedUntil: Double?  // MusicBrainz said it is busy: nothing before this
}

// What to ask MusicBrainz next.
enum RadarStep: Equatable {
    case findArtist(RadarArtist)
    case releases(RadarArtist, id: String)
}

enum ReleaseRadar {
    static let settingKey = "releaseRadar"      // Bool in UserDefaults, default true
    static let settingDefault = true
    static let newDays = 90
    static let mostArtists = 20
    static let mostCards = 30
    static let day: Double = 86_400
    static let idSeconds: Double = 30 * 86_400
    static let backOffSeconds: Double = 600     // after MusicBrainz stayed busy through every try

    // MARK: names

    // A name made plain, as the desktop compares names: no case, accents, brackets or punctuation.
    static func plainName(_ name: String) -> String {
        var kept = ""
        var depth = 0
        for letter in LibraryIndex.fold(String(name.prefix(while: { !$0.isNewline }))) {
            if "([{".contains(letter) {
                depth += 1
            } else if ")]}".contains(letter) {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                kept.append(letter)
            }
        }
        return withoutSuffix(kept).filter { $0.isLetter || $0.isNumber }
    }

    private static func withoutSuffix(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespaces)
        for suffix in [" - single", " - ep"] where out.lowercased().hasSuffix(suffix) {
            out = String(out.dropLast(suffix.count))
        }
        return out
    }

    // Bracketed words that make it another release; any other bracket ("(Deluxe Edition)") is left out.
    private static let versionWords: Set<String> = ["version", "remix", "edit", "live", "acoustic", "mix",
                                                    "remaster", "remastered", "instrumental", "demo"]

    // The key a library album and a release share when their titles match (the desktop's match_key).
    static func titleKey(_ title: String) -> String {
        func words(_ text: String) -> [String] {
            text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        var kept = ""
        var inside = ""
        var closer: Character?
        for letter in withoutSuffix(LibraryIndex.fold(title)) {
            if let close = closer {
                if letter == close {
                    if words(inside).contains(where: { versionWords.contains($0) }) { kept += " \(inside) " }
                    inside = ""
                    closer = nil
                } else {
                    inside.append(letter)
                }
            } else if letter == "(" || letter == "[" {
                closer = letter == "(" ? ")" : "]"
            } else {
                kept.append(letter)
            }
        }
        kept += " \(inside)"   // a bracket never closed stays
        let out = words(kept).joined(separator: " ")
        // A title that is all brackets or signs is compared as it is.
        return out.isEmpty ? LibraryIndex.fold(title).trimmingCharacters(in: .whitespaces) : out
    }

    // The first artist of a credit, spelled as the library spells it.
    static func leadName(_ credit: String) -> String {
        let first = SuggestLess.firstArtist(credit)
        if let found = credit.range(of: first, options: [.caseInsensitive, .diacriticInsensitive]) {
            return String(credit[found])
        }
        return first
    }

    // MARK: who to watch

    // The 20 artists with the most plays and likes. Songs set to "never suggest" do not count.
    static func watched(tracks: [Track], usage: [String: TrackUsage], likes: [String: Bool],
                        suggest: SuggestLess) -> [RadarArtist] {
        let never = Set(suggest.entries.filter { $0.level == .never }.map { $0.key })
        var seen: [String: RadarArtist] = [:]       // each credit is only taken apart once
        var weight: [String: Int] = [:]
        var names: [String: String] = [:]
        for track in tracks {
            let liked = likes[track.key] ?? ((track.userRating ?? 0) >= MixMath.likedRating)
            let value = MixMath.plays(track, usage: usage) + (liked ? 1 : 0)
            guard value > 0, never.isEmpty || !never.contains(SuggestLess.key(for: track)) else { continue }
            let credit = track.shownArtist
            let artist: RadarArtist
            if let found = seen[credit] {
                artist = found
            } else {
                let name = leadName(credit)
                artist = RadarArtist(key: plainName(name), name: name)
                seen[credit] = artist
            }
            guard !artist.key.isEmpty, artist.key != "variousartists" else { continue }
            weight[artist.key, default: 0] += value
            if names[artist.key] == nil { names[artist.key] = artist.name }
        }
        let top = weight.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return top.prefix(mostArtists).map { RadarArtist(key: $0.key, name: names[$0.key] ?? $0.key) }
    }

    // What the library has, as artist and album title keys.
    static func owned(albums: [Album]) -> Set<String> {
        Set(albums.map { ownedKey(artist: plainName(leadName($0.artist)), title: $0.title) })
    }

    static func ownedKey(artist: String, title: String) -> String {
        artist + "\u{1f}" + titleKey(title)
    }

    // MARK: what MusicBrainz says

    // A phrase for MusicBrainz's search: quoted, without what its search language treats as its own.
    static func artistQuery(_ name: String) -> String {
        let kept = String(name.map { "\"\\".contains($0) ? " " : $0 })
        return "artist:\"" + kept.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + "\""
    }

    // The search for one artist's albums, EPs and singles since the year 90 days ago (a year only, so that
    // a release dated "2026" still counts).
    static func releaseQuery(artistID: String, today: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let year = calendar.component(.year, from: Date(timeIntervalSince1970: Double(today - newDays) * day))
        return "arid:\(artistID) AND firstreleasedate:[\(year) TO *]"
            + " AND (primarytype:album OR primarytype:ep OR primarytype:single)"
    }

    // The named list in an answer; nil when the answer is not one (so it is not remembered).
    static func rows(_ data: Data, _ field: String) -> [[String: Any]]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = root[field] as? [Any] else { return nil }
        return list.compactMap { $0 as? [String: Any] }
    }

    // The id of the artist by that very name MusicBrainz is sure of (score 90 or more).
    static func artistID(_ rows: [[String: Any]], name: String) -> String? {
        let wanted = plainName(name)
        guard !wanted.isEmpty else { return nil }
        for row in rows {
            let score = (row["score"] as? Int) ?? (row["score"] as? String).flatMap { Int($0) } ?? 0
            if score >= 90, let found = row["name"] as? String, plainName(found) == wanted,
               let id = row["id"] as? String, isID(id) {
                return id
            }
        }
        return nil
    }

    // MusicBrainz ids are letters, digits and dashes; nothing else goes into an address.
    static func isID(_ id: String) -> Bool {
        !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    // Albums, EPs and singles; live albums, compilations, remixes and the like are dropped.
    static func releases(_ rows: [[String: Any]]) -> [RadarRelease] {
        rows.compactMap { row in
            guard let id = row["id"] as? String, isID(id),
                  let title = row["title"] as? String, !title.isEmpty,
                  let kind = row["primary-type"] as? String, ["Album", "EP", "Single"].contains(kind),
                  (row["secondary-types"] as? [Any] ?? []).isEmpty,
                  let date = row["first-release-date"] as? String, span(date) != nil else { return nil }
            return RadarRelease(id: id, title: title, kind: kind, date: date)
        }
    }

    // MARK: dates

    // Days since 1970 of a date (Howard Hinnant's days_from_civil).
    static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yoe = y - era * 400
        let doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    // The first and last day a date can mean: "2026" is the whole year, "2026-11" the whole month.
    static func span(_ date: String) -> (first: Int, last: Int)? {
        let parts = date.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), let year = parts[0], (1900...2200).contains(year) else { return nil }
        if parts.count == 1 {
            return (dayNumber(year: year, month: 1, day: 1), dayNumber(year: year, month: 12, day: 31))
        }
        guard let month = parts[1], (1...12).contains(month) else { return nil }
        let start = dayNumber(year: year, month: month, day: 1)
        let next = month == 12 ? dayNumber(year: year + 1, month: 1, day: 1)
            : dayNumber(year: year, month: month + 1, day: 1)
        if parts.count == 2 { return (start, next - 1) }
        guard let number = parts[2], number >= 1, start + number - 1 < next else { return nil }
        return (start + number - 1, start + number - 1)
    }

    // New within the last 90 days, or still to come.
    static func isRecent(_ date: String, today: Int) -> Bool {
        guard let span = span(date) else { return false }
        return span.last >= today - newDays
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                 "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func when(_ date: String, today: Int) -> String {
        guard let span = span(date) else { return "" }
        let parts = date.split(separator: "-").compactMap { Int($0) }
        let upcoming = span.first > today
        if parts.count == 1 { return upcoming ? "Out in \(parts[0])" : "\(parts[0])" }
        let month = months[parts[1] - 1]
        if parts.count == 2 { return upcoming ? "Out in \(month) \(parts[0])" : "\(month) \(parts[0])" }
        if upcoming {
            // A year far off is named, so it is not taken for this one.
            return "Out \(parts[2]) \(month)" + (span.first - today > 300 ? " \(parts[0])" : "")
        }
        let ago = today - span.first
        return ago == 0 ? "Today" : ago == 1 ? "1 day ago" : "\(ago) days ago"
    }

    // MARK: the shelf

    // Upcoming first, the nearest first; then the newest first. Each once, at most 30, none the library has.
    static func cards(artists: [RadarArtist], state: RadarState, owned: Set<String>, today: Int) -> [RadarCard] {
        var found: [(first: Int, card: RadarCard)] = []
        var ids: Set<String> = []
        for artist in artists {
            for release in state.fetched[artist.key]?.releases ?? [] {
                guard isRecent(release.date, today: today), let span = span(release.date),
                      !owned.contains(ownedKey(artist: artist.key, title: release.title)),
                      ids.insert(release.id).inserted else { continue }
                found.append((span.first, RadarCard(id: release.id, artist: artist.name, title: release.title,
                                                    kind: release.kind, when: when(release.date, today: today))))
            }
        }
        found.sort { a, b in
            let aUp = a.first > today, bUp = b.first > today
            if aUp != bUp { return aUp }
            if a.first != b.first { return aUp ? a.first < b.first : a.first > b.first }
            return (a.card.artist, a.card.title, a.card.id) < (b.card.artist, b.card.title, b.card.id)
        }
        return found.prefix(mostCards).map { $0.card }
    }

    // MARK: what to ask next

    // Whether something done at `at` is still good (a clock that went back counts as stale).
    static func isFresh(_ at: Double, now: Double, for seconds: Double) -> Bool {
        now >= at && now - at < seconds
    }

    static func isBlocked(_ state: RadarState, now: Double) -> Bool {
        guard let until = state.blockedUntil else { return false }
        return now < until && until - now <= backOffSeconds
    }

    // nil when there is nothing to ask. `skipped` are artists whose answer could not be read in this round.
    static func nextStep(artists: [RadarArtist], state: RadarState, now: Double, skipped: Set<String>) -> RadarStep? {
        if isBlocked(state, now: now) { return nil }
        if let done = state.roundDoneAt, isFresh(done, now: now, for: day) { return nil }
        for artist in artists where !skipped.contains(artist.key) {
            guard let known = state.ids[artist.key], isFresh(known.at, now: now, for: idSeconds) else {
                return .findArtist(artist)
            }
            guard let id = known.id else { continue }
            if let fetched = state.fetched[artist.key], isFresh(fetched.at, now: now, for: day) { continue }
            return .releases(artist, id: id)
        }
        return nil
    }

    static func appleMusicURL(artist: String, title: String) -> URL? {
        URL(string: "https://music.apple.com/search?term="
            + GufyServerClient.percentEncoded("\(artist) \(title)"))
    }
}

// Made-up releases for the demo (-FakePlex with -FakeRadar), so the UI tests never use the network.
enum ReleaseRadarFake {
    static func cards(today: Int) -> [RadarCard] {
        func date(_ offset: Int) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let parts = calendar.dateComponents([.year, .month, .day],
                                                from: Date(timeIntervalSince1970: Double(today + offset) * 86_400))
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        let artist = RadarArtist(key: "auroravale", name: "Aurora Vale")
        var state = RadarState()
        state.fetched[artist.key] = .init(at: 0, releases: [
            RadarRelease(id: "fake-1", title: "Tidewater Letters", kind: "Album", date: date(16)),
            RadarRelease(id: "fake-2", title: "Quiet Engine", kind: "Single", date: date(-3)),
            RadarRelease(id: "fake-3", title: "A Much Longer Release Title That Needs Two Lines", kind: "EP",
                         date: date(-40))
        ])
        return ReleaseRadar.cards(artists: [artist], state: state, owned: [], today: today)
    }
}
