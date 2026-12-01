import Foundation

// One line of a top list: an id (song key, album key or artist name) with its totals.
struct RankedItem: Codable, Equatable, Identifiable {
    let id: String
    var plays: Int
    var seconds: Int
}

// Everything the stats page shows, worked out from the history.
struct ListeningStats: Codable, Equatable {
    var weekSeconds = 0
    var weekPlays = 0
    var allSeconds = 0
    var allPlays = 0
    var topArtists: [RankedItem] = []
    var topAlbums: [RankedItem] = []
    var topSongs: [RankedItem] = []
    var currentStreak = 0
    var bestStreak = 0
    var grid: [[Int]] = Array(repeating: Array(repeating: 0, count: 24), count: 7)  // [Monday...Sunday][hour] plays

    var isEmpty: Bool { allPlays == 0 }
}

// The stats maths: plain functions of the history, a calendar and "now", so they can be
// tested with fixed dates and time zones.
enum StatsMath {
    static let topCount = 10

    // Whole days since 1 Jan 2000 in the calendar's own time zone (so a day starts at
    // local midnight, and daylight saving shifts do not matter).
    static func dayIndex(_ date: Date, calendar: Calendar) -> Int {
        var base = DateComponents()
        base.year = 2000
        base.month = 1
        base.day = 1
        guard let start = calendar.date(from: base) else { return 0 }
        return calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
    }

    // The day index of an archive day like "2023-05-17".
    static func dayIndex(text: String, calendar: Calendar) -> Int? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        guard let date = calendar.date(from: comps) else { return nil }
        return dayIndex(date, calendar: calendar)
    }

    // Days in a row with at least one play. The current streak is still alive when today
    // has no play yet but yesterday had one.
    static func streaks(days: Set<Int>, today: Int) -> (current: Int, best: Int) {
        var current = 0
        var cursor = days.contains(today) ? today : today - 1
        while days.contains(cursor) {
            current += 1
            cursor -= 1
        }
        var best = 0
        var run = 0
        var previous: Int?
        for day in days.sorted() {
            if let before = previous, day == before + 1 { run += 1 } else { run = 1 }
            best = max(best, run)
            previous = day
        }
        return (current, best)
    }

    // 0 = Monday ... 6 = Sunday.
    static func weekdayIndex(_ date: Date, calendar: Calendar) -> Int {
        return (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func rank(_ totals: [String: (plays: Int, seconds: Int)]) -> [RankedItem] {
        let items = totals.map { RankedItem(id: $0.key, plays: $0.value.plays, seconds: $0.value.seconds) }
        return items.sorted { a, b in
            if a.plays != b.plays { return a.plays > b.plays }
            if a.seconds != b.seconds { return a.seconds > b.seconds }
            return a.id < b.id
        }
    }

    static func compute(records: [PlayRecord], archive: HistoryArchive, now: Date,
                        calendar: Calendar) -> ListeningStats {
        var stats = ListeningStats()
        var artists: [String: (plays: Int, seconds: Int)] = [:]
        var albums: [String: (plays: Int, seconds: Int)] = [:]
        var songs: [String: (plays: Int, seconds: Int)] = [:]
        var days = Set<Int>()
        let week = calendar.dateInterval(of: .weekOfYear, for: now)

        func add(_ totals: inout [String: (plays: Int, seconds: Int)], _ id: String, _ plays: Int, _ seconds: Int) {
            guard !id.isEmpty else { return }
            let old = totals[id] ?? (0, 0)
            totals[id] = (old.plays + plays, old.seconds + seconds)
        }

        for row in archive.rows {
            add(&artists, row.artist, row.plays, row.seconds)
            add(&albums, row.album, row.plays, row.seconds)
            add(&songs, row.track, row.plays, row.seconds)
            stats.allPlays += row.plays
            stats.allSeconds += row.seconds
        }
        for text in archive.days {
            if let day = dayIndex(text: text, calendar: calendar) { days.insert(day) }
        }
        for record in records {
            let date = Date(timeIntervalSince1970: TimeInterval(record.time))
            add(&artists, record.artist, 1, record.seconds)
            add(&albums, record.album, 1, record.seconds)
            add(&songs, record.track, 1, record.seconds)
            stats.allPlays += 1
            stats.allSeconds += record.seconds
            days.insert(dayIndex(date, calendar: calendar))
            if let week = week, date >= week.start && date < week.end {
                stats.weekPlays += 1
                stats.weekSeconds += record.seconds
            }
            let hour = calendar.component(.hour, from: date)
            stats.grid[weekdayIndex(date, calendar: calendar)][hour] += 1
        }
        stats.topArtists = Array(rank(artists).prefix(topCount))
        stats.topAlbums = Array(rank(albums).prefix(topCount))
        stats.topSongs = Array(rank(songs).prefix(topCount))
        let found = streaks(days: days, today: dayIndex(now, calendar: calendar))
        stats.currentStreak = found.current
        stats.bestStreak = found.best
        return stats
    }

    // "12h 05m", "42m", "0m": a listening time for the page.
    static func timeText(seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes >= 60 {
            let m = minutes % 60
            return "\(minutes / 60)h \(m < 10 ? "0" : "")\(m)m"
        }
        return "\(minutes)m"
    }
}
