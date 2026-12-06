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
        return FirstHeardIndex()   // TODO(builder A)
    }

    // Distinct non-empty artist names over records and archive rows.
    static func artistCount(records: [PlayRecord], archive: HistoryArchive) -> Int {
        return 0   // TODO(builder A)
    }

    // See ArtistListening for every field's rule. `months`: entry 11 counts records in the calendar month of `now`,
    // entry 10 the month before, ... entry 0 the month 11 months before; records outside that window are not in it.
    static func artist(_ name: String, records: [PlayRecord], archive: HistoryArchive, now: Date,
                       calendar: Calendar) -> ArtistListening {
        return ArtistListening()   // TODO(builder A)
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
        return []   // TODO(builder A)
    }

    // Per ladder the smallest rung not reached yet, in `ladders` order; a ladder whose top rung is reached has none.
    static func next(stats: ListeningStats, artistCount: Int) -> [Milestone] {
        return []   // TODO(builder A)
    }

    // Calendar years (in `calendar`'s time zone) that have at least one record, newest first.
    static func yearsWithPlays(records: [PlayRecord], calendar: Calendar) -> [Int] {
        return []   // TODO(builder A)
    }

    // The year the Home card offers: in December the current year, in January the year before, otherwise nil.
    static func reviewSeason(now: Date, calendar: Calendar) -> Int? {
        return nil   // TODO(builder A)
    }

    // The review of one calendar year in `calendar`'s time zone (see YearReview's fields); nil when no record falls in it.
    static func yearReview(year: Int, records: [PlayRecord], archive: HistoryArchive,
                           calendar: Calendar) -> YearReview? {
        return nil   // TODO(builder A)
    }
}
