import Foundation

// Batch 7 listening facts: first heard, artist stats, milestones and the year in review.
// All pure functions of the history (records from history.jsonl + the archive), so tests give fixed answers.
// ListeningModel computes them off the main thread next to ListeningStats and caches them; they are recomputed
// only when the history or the day changed (DESIGN "Listening history"). Artists are matched by exact name
// (PlayRecord.artist is the album's artist name); empty keys and names are skipped everywhere.

// When a song, album or artist was first played.
enum FirstHeard: Equatable {
    case at(Int)        // seconds since 1970 of the earliest counted play
    case longAgo        // only in an archive row written before rows kept dates: "over 2 years ago"

    // Earlier of two. `.longAgo` is older than any `.at` (archived plays are older than every record).
    static func earlier(_ a: FirstHeard?, _ b: FirstHeard?) -> FirstHeard? {
        guard let a else { return b }
        guard let b else { return a }
        if case .at(let x) = a, case .at(let y) = b { return .at(min(x, y)) }
        return .longAgo
    }
}

struct FirstHeardIndex: Equatable {
    var songs: [String: FirstHeard] = [:]     // by Plex track key
    var albums: [String: FirstHeard] = [:]    // by Plex album key
    var artists: [String: FirstHeard] = [:]   // by artist name
}

// "Your listening" on an artist page.
struct ArtistListening: Equatable {
    var plays = 0                 // records + archive rows of this artist
    var seconds = 0               // records + archive rows
    var rank: Int?                // 1 = most played artist, StatsMath.rank order over ALL artists; nil without plays
    var firstHeard: FirstHeard?   // as in FirstHeardIndex.artists
    var lastPlayed: Int?          // latest record time; nil when the artist only has archived plays
    var topSong: RankedItem?      // their most played song, StatsMath.rank order over records + archive rows
    var months = Array(repeating: 0, count: 12)   // PLAYS per calendar month (records only), oldest first;
                                                  // the last entry is the month of `now`
}

struct Milestone: Equatable, Hashable, Identifiable {
    enum Kind: String, CaseIterable {
        case plays, hours, streak, artists
    }
    let kind: Kind
    let value: Int
    var id: String { "\(kind.rawValue).\(value)" }

    // "100 plays", "1,000 plays", "10 hours", "7-day streak", "25 artists".
    var title: String {
        let number = Milestone.grouped(value)
        switch kind {
        case .plays: return "\(number) plays"
        case .hours: return "\(number) hours"
        case .streak: return "\(number)-day streak"
        case .artists: return "\(number) artists"
        }
    }

    // 25000 -> "25,000" (fixed commas, the same on every phone, so tests and share cards agree).
    static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return value < 0 ? "-" + out : out
    }
}

// One calendar year of listening (records only: the archive has no per-play dates).
struct YearReview: Equatable {
    var year: Int
    var plays = 0
    var seconds = 0
    var daysListened = 0          // distinct calendar days of the year with a play
    var bestStreak = 0            // longest run of consecutive play days INSIDE the year (runs stop at 1 Jan / 31 Dec)
    var topArtists: [RankedItem] = []   // first 5, StatsMath.rank order
    var topSongs: [RankedItem] = []     // first 5
    var topAlbums: [RankedItem] = []    // first 5
    var months = Array(repeating: 0, count: 12)   // SECONDS listened per month, January first
    var topMonth: Int?            // 1...12 with the most seconds; the earlier month on a tie
    var newArtists = 0            // artists whose first play ever (FirstHeardIndex, archive included) is in this year
    var firstSong: PlayRecord?    // the year's earliest play (smallest time; on a tie the first in the array)
    var busiestHour: Int?         // 0...23 with the most plays; the earlier hour on a tie

    var minutes: Int { seconds / 60 }
}

enum ListeningFacts {
    static let topCount = 5

    // The milestone ladders, in display order.
    static let ladders: [(kind: Milestone.Kind, values: [Int])] = [
        (.plays, [100, 500, 1000, 2500, 5000, 10000, 25000]),
        (.hours, [10, 50, 100, 250, 500, 1000]),
        (.streak, [7, 30, 100, 365]),
        (.artists, [25, 50, 100, 250, 500]),
    ]

    // Earliest play per song, album and artist. A record gives `.at(time)`; an archive row gives `.at(row.first)`,
    // or `.longAgo` when its `first` is nil. Several sources for one key: FirstHeard.earlier.
    static func firstHeard(records: [PlayRecord], archive: HistoryArchive) -> FirstHeardIndex {
        var index = FirstHeardIndex()
        // Remember the earlier of the known time and a new candidate.
        func note(_ map: inout [String: FirstHeard], _ key: String, _ found: FirstHeard) {
            guard !key.isEmpty else { return }
            map[key] = FirstHeard.earlier(map[key], found)
        }
        for row in archive.rows {
            let found: FirstHeard = row.first.map { .at($0) } ?? .longAgo
            note(&index.songs, row.track, found)
            note(&index.albums, row.album, found)
            note(&index.artists, row.artist, found)
        }
        for record in records {
            let found = FirstHeard.at(record.time)
            note(&index.songs, record.track, found)
            note(&index.albums, record.album, found)
            note(&index.artists, record.artist, found)
        }
        return index
    }

    // Distinct non-empty artist names over records and archive rows.
    static func artistCount(records: [PlayRecord], archive: HistoryArchive) -> Int {
        var names = Set<String>()
        for row in archive.rows where !row.artist.isEmpty { names.insert(row.artist) }
        for record in records where !record.artist.isEmpty { names.insert(record.artist) }
        return names.count
    }

    // See ArtistListening for every field's rule. `months`: entry 11 counts records in the calendar month of `now`,
    // entry 10 the month before, ... entry 0 the month 11 months before; records outside that window are not in it.
    static func artist(_ name: String, records: [PlayRecord], archive: HistoryArchive, now: Date,
                       calendar: Calendar) -> ArtistListening {
        guard !name.isEmpty else { return ArtistListening() }
        var all: [String: (plays: Int, seconds: Int)] = [:]       // every artist, for the rank
        var songs: [String: (plays: Int, seconds: Int)] = [:]     // this artist's songs
        var result = ArtistListening()
        func add(_ totals: inout [String: (plays: Int, seconds: Int)], _ id: String, _ plays: Int, _ seconds: Int) {
            guard !id.isEmpty else { return }
            let old = totals[id] ?? (0, 0)
            totals[id] = (old.plays + plays, old.seconds + seconds)
        }
        for row in archive.rows {
            add(&all, row.artist, row.plays, row.seconds)
            if row.artist == name {
                result.plays += row.plays
                result.seconds += row.seconds
                add(&songs, row.track, row.plays, row.seconds)
            }
        }
        let nowParts = calendar.dateComponents([.year, .month], from: now)
        let y0 = nowParts.year ?? 0
        let m0 = nowParts.month ?? 0
        for record in records {
            add(&all, record.artist, 1, record.seconds)
            guard record.artist == name else { continue }
            result.plays += 1
            result.seconds += record.seconds
            add(&songs, record.track, 1, record.seconds)
            if record.time > (result.lastPlayed ?? Int.min) { result.lastPlayed = record.time }
            let parts = calendar.dateComponents([.year, .month], from: Date(timeIntervalSince1970: TimeInterval(record.time)))
            let back = (y0 - (parts.year ?? 0)) * 12 + (m0 - (parts.month ?? 0))
            if back >= 0 && back <= 11 { result.months[11 - back] += 1 }
        }
        guard result.plays > 0 else { return ArtistListening() }
        if let position = StatsMath.rank(all).firstIndex(where: { $0.id == name }) { result.rank = position + 1 }
        result.firstHeard = firstHeard(records: records, archive: archive).artists[name]
        result.topSong = StatsMath.rank(songs).first
        return result
    }

    // The value each ladder is measured against: plays = stats.allPlays, hours = stats.allSeconds / 3600 (rounded down),
    // streak = stats.bestStreak, artists = artistCount.
    static func measure(_ kind: Milestone.Kind, stats: ListeningStats, artistCount: Int) -> Int {
        switch kind {
        case .plays: return stats.allPlays
        case .hours: return stats.allSeconds / 3600
        case .streak: return stats.bestStreak
        case .artists: return artistCount
        }
    }

    // Every rung reached (value <= measure), ladders in `ladders` order, values ascending.
    static func reached(stats: ListeningStats, artistCount: Int) -> [Milestone] {
        var out: [Milestone] = []
        for ladder in ladders {
            let value = measure(ladder.kind, stats: stats, artistCount: artistCount)
            for rung in ladder.values.sorted() where rung <= value { out.append(Milestone(kind: ladder.kind, value: rung)) }
        }
        return out
    }

    // Per ladder the smallest rung not reached yet, in `ladders` order; a ladder whose top rung is reached has none.
    static func next(stats: ListeningStats, artistCount: Int) -> [Milestone] {
        var out: [Milestone] = []
        for ladder in ladders {
            let value = measure(ladder.kind, stats: stats, artistCount: artistCount)
            if let rung = ladder.values.sorted().first(where: { $0 > value }) {
                out.append(Milestone(kind: ladder.kind, value: rung))
            }
        }
        return out
    }

    // Calendar years (in `calendar`'s time zone) that have at least one record, newest first.
    static func yearsWithPlays(records: [PlayRecord], calendar: Calendar) -> [Int] {
        var years = Set<Int>()
        for record in records {
            years.insert(calendar.component(.year, from: Date(timeIntervalSince1970: TimeInterval(record.time))))
        }
        return years.sorted(by: >)
    }

    // The year the Home card offers: in December the current year, in January the year before, otherwise nil.
    static func reviewSeason(now: Date, calendar: Calendar) -> Int? {
        let parts = calendar.dateComponents([.year, .month], from: now)
        guard let year = parts.year, let month = parts.month else { return nil }
        if month == 12 { return year }
        if month == 1 { return year - 1 }
        return nil
    }

    // The review of one calendar year in `calendar`'s time zone (see YearReview's fields); nil when no record falls in it.
    static func yearReview(year: Int, records: [PlayRecord], archive: HistoryArchive,
                           calendar: Calendar) -> YearReview? {
        // Only this year's records, each with its date worked out once.
        var mine: [(record: PlayRecord, date: Date)] = []
        for record in records {
            let date = Date(timeIntervalSince1970: TimeInterval(record.time))
            if calendar.component(.year, from: date) == year { mine.append((record, date)) }
        }
        guard !mine.isEmpty else { return nil }

        var review = YearReview(year: year)
        var artists: [String: (plays: Int, seconds: Int)] = [:]
        var songs: [String: (plays: Int, seconds: Int)] = [:]
        var albums: [String: (plays: Int, seconds: Int)] = [:]
        var days = Set<Int>()
        var hours = Array(repeating: 0, count: 24)
        var first = mine[0]
        func add(_ totals: inout [String: (plays: Int, seconds: Int)], _ id: String, _ seconds: Int) {
            guard !id.isEmpty else { return }
            let old = totals[id] ?? (0, 0)
            totals[id] = (old.plays + 1, old.seconds + seconds)
        }
        for item in mine {
            let record = item.record
            review.plays += 1
            review.seconds += record.seconds
            days.insert(StatsMath.dayIndex(item.date, calendar: calendar))
            add(&artists, record.artist, record.seconds)
            add(&songs, record.track, record.seconds)
            add(&albums, record.album, record.seconds)
            let month = calendar.component(.month, from: item.date)
            review.months[month - 1] += record.seconds
            hours[calendar.component(.hour, from: item.date)] += 1
            if record.time < first.record.time { first = item }   // strict: a tie keeps the earlier array entry
        }
        review.daysListened = days.count
        review.bestStreak = StatsMath.streaks(days: days, today: days.max() ?? 0).best
        review.topArtists = Array(StatsMath.rank(artists).prefix(topCount))
        review.topSongs = Array(StatsMath.rank(songs).prefix(topCount))
        review.topAlbums = Array(StatsMath.rank(albums).prefix(topCount))
        review.firstSong = first.record

        // Top month: most seconds, earlier month on a tie; with no seconds at all, the month of the first play.
        var bestMonth = 0
        for m in 1..<12 where review.months[m] > review.months[bestMonth] { bestMonth = m }
        if review.months[bestMonth] > 0 {
            review.topMonth = bestMonth + 1
        } else {
            review.topMonth = calendar.component(.month, from: first.date)
        }

        // Busiest hour: most plays, earlier hour on a tie.
        var bestHour = 0
        for h in 1..<24 where hours[h] > hours[bestHour] { bestHour = h }
        review.busiestHour = bestHour

        // New artists: first ever play (archive included) falls in this year.
        let heard = firstHeard(records: records, archive: archive).artists
        for name in artists.keys {
            if case .at(let t)? = heard[name],
               calendar.component(.year, from: Date(timeIntervalSince1970: TimeInterval(t))) == year {
                review.newArtists += 1
            }
        }
        return review
    }
}
