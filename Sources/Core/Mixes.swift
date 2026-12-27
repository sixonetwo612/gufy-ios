import Foundation

// How much one song was played, worked out from the listening history.
struct TrackUsage: Codable, Equatable {
    var last30 = 0          // plays in the last 30 days
    var old = 0             // plays more than 90 days ago (the archive counts as old)
    var total = 0           // all plays in the history
    var lastPlayed = 0      // seconds since 1970 of the latest play, 0 = never
}

// A ready-made list of songs.
struct Mix: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var blurb: String
    var trackKeys: [String]
}

// A saved set of mixes, so they are not rebuilt every time the app opens.
struct MixCache: Codable, Equatable {
    var builtAt: Int
    var mixes: [Mix]
    var radioAvailable: Bool?     // nil = not asked yet
    var version: Int?             // which set of mixes it holds (nil = before Discover and Daily mix)
}

enum MixSchedule {
    static let day = 86_400
    static let retry = 3_600
    static let version = 2

    // Rebuild when there is no cache, when it is a day old, or (when it came out empty,
    // e.g. the library was not loaded yet) when it is an hour old.
    static func shouldRebuild(builtAt: Int?, mixCount: Int, now: Int) -> Bool {
        guard let builtAt = builtAt else { return true }
        let age = now - builtAt
        if age >= day { return true }
        return mixCount == 0 && age >= retry
    }

    // Also rebuild after an app update that added mixes, and after local midnight (Daily mix and Discover).
    static func isOutdated(_ cache: MixCache, now: Int, calendar: Calendar) -> Bool {
        func day(_ time: Int) -> Int {
            CoverOfDay.day(Date(timeIntervalSince1970: TimeInterval(time)), calendar: calendar)
        }
        return cache.version != version || day(cache.builtAt) != day(now)
    }
}

enum MixMath {
    static let dayLength = 86_400
    static let cap = 30
    static let likedCap = 100
    static let minimum = 3

    // Plays per song, counted from the recent plays plus the archive of old ones.
    static func usage(records: [PlayRecord], archive: HistoryArchive, now: Int) -> [String: TrackUsage] {
        var result: [String: TrackUsage] = [:]
        for row in archive.rows {
            var item = result[row.track] ?? TrackUsage()
            item.old += row.plays
            item.total += row.plays
            result[row.track] = item
        }
        for record in records {
            var item = result[record.track] ?? TrackUsage()
            add(record.time, to: &item, now: now)
            result[record.track] = item
        }
        return result
    }

    // One more play (used while the app runs, so the usage stays current).
    static func add(_ time: Int, to item: inout TrackUsage, now: Int) {
        item.total += 1
        item.lastPlayed = max(item.lastPlayed, time)
        if time >= now - 30 * dayLength {
            item.last30 += 1
        } else if time < now - 90 * dayLength {
            item.old += 1
        }
    }

    // On repeat: played at least twice in the last 30 days, most played first.
    static func onRepeat(tracks: [Track], usage: [String: TrackUsage]) -> [String] {
        let list = tracks.filter { (usage[$0.key]?.last30 ?? 0) >= 2 }
        let sorted = list.sorted { a, b in
            let ua = usage[a.key] ?? TrackUsage(), ub = usage[b.key] ?? TrackUsage()
            if ua.last30 != ub.last30 { return ua.last30 > ub.last30 }
            if ua.total != ub.total { return ua.total > ub.total }
            return a.key < b.key
        }
        return sorted.prefix(cap).map { $0.key }
    }

    // Rediscover: played at least 3 times more than 3 months ago, and not since.
    static func rediscover(tracks: [Track], usage: [String: TrackUsage], now: Int) -> [String] {
        let limit = now - 90 * dayLength
        let list = tracks.filter {
            guard let item = usage[$0.key] else { return false }
            return item.old >= 3 && item.lastPlayed < limit
        }
        let sorted = list.sorted { a, b in
            let ua = usage[a.key] ?? TrackUsage(), ub = usage[b.key] ?? TrackUsage()
            if ua.old != ub.old { return ua.old > ub.old }
            return a.key < b.key
        }
        return sorted.prefix(cap).map { $0.key }
    }

    // How often a song was played: the larger of Plex's count and the app's own.
    static func plays(_ track: Track, usage: [String: TrackUsage]) -> Int {
        max(track.viewCount ?? 0, usage[track.key]?.total ?? 0)
    }

    // Deep cuts: songs that are hardly played by the five artists played most.
    // The artists take turns, each with their least played songs first.
    static func deepCuts(tracks: [Track], usage: [String: TrackUsage]) -> [String] {
        var byArtist: [String: [Track]] = [:]
        var artistPlays: [String: Int] = [:]
        for track in tracks where !track.artist.isEmpty {
            byArtist[track.artist, default: []].append(track)
            artistPlays[track.artist, default: 0] += plays(track, usage: usage)
        }
        let top = artistPlays.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(5).map { $0.key }
        var queues: [[Track]] = []
        for artist in top {
            let songs = byArtist[artist] ?? []
            let mean = Double(artistPlays[artist] ?? 0) / Double(max(songs.count, 1))
            let rare = songs.filter {
                let count = plays($0, usage: usage)
                return count <= 1 || Double(count) <= mean / 2
            }
            queues.append(rare.sorted { a, b in
                let pa = plays(a, usage: usage), pb = plays(b, usage: usage)
                return pa != pb ? pa < pb : a.key < b.key
            })
        }
        var result: [String] = []
        var round = 0
        while result.count < cap {
            var added = false
            for queue in queues where round < queue.count && result.count < cap {
                result.append(queue[round].key)
                added = true
            }
            if !added { break }
            round += 1
        }
        return result
    }

    // Liked songs: liked in the app, or rated 10 (five stars) in Plex. Newest first.
    static func liked(tracks: [Track], likes: [String: Bool]) -> [String] {
        let list = tracks.filter { likes[$0.key] ?? (($0.userRating ?? 0) >= 10) }
        let sorted = list.sorted { $0.addedAt != $1.addedAt ? $0.addedAt > $1.addedAt : $0.key < $1.key }
        return sorted.prefix(likedCap).map { $0.key }
    }

    // All the mixes that have enough songs.
    static func build(tracks: [Track], usage: [String: TrackUsage], likes: [String: Bool], now: Int,
                      calendar: Calendar = .current, suggest: SuggestLess = SuggestLess()) -> [Mix] {
        let date = Date(timeIntervalSince1970: TimeInterval(now))
        let weekStart = weekdayName(calendar.firstWeekday)
        let all: [(Mix, Int)] = [
            (Mix(id: "onrepeat", title: "On repeat", blurb: "What you played most this month",
                 trackKeys: onRepeat(tracks: tracks, usage: usage)), minimum),
            (Mix(id: "daily", title: "Daily mix", blurb: "New every day.",
                 trackKeys: dailyMix(tracks: tracks, usage: usage, likes: likes, date: date,
                                     calendar: calendar, suggest: suggest)), freshMinimum),
            (Mix(id: "discover", title: "Discover", blurb: "Songs you have never played. New every \(weekStart).",
                 trackKeys: discover(tracks: tracks, usage: usage, likes: likes, date: date,
                                     calendar: calendar, suggest: suggest)), freshMinimum),
            (Mix(id: "rediscover", title: "Rediscover", blurb: "Old favourites you have not played in a while",
                 trackKeys: rediscover(tracks: tracks, usage: usage, now: now)), minimum),
            (Mix(id: "deepcuts", title: "Deep cuts", blurb: "Quiet gems from your favourite artists",
                 trackKeys: deepCuts(tracks: tracks, usage: usage)), minimum),
            (Mix(id: "liked", title: "Liked songs", blurb: "Everything you gave a heart",
                 trackKeys: liked(tracks: tracks, likes: likes)), 1),
        ]
        return all.filter { $0.0.trackKeys.count >= $0.1 }.map { $0.0 }
    }
}

// The "nearest" request: songs that sound like one song (Plex's own sonic analysis).
enum PlexRadio {
    static func nearestURL(server: PlexServer, key: String, limit: Int = 50) -> String {
        server.uri + "/library/metadata/\(PlexClient.encode(key))/nearest?limit=\(limit)"
    }
}

protocol PlexRadioFetching {
    func nearest(server: PlexServer, trackKey: String, limit: Int) async throws -> [Track]
}

extension PlexClient: PlexRadioFetching {
    func nearest(server: PlexServer, trackKey: String, limit: Int) async throws -> [Track] {
        guard let url = URL(string: PlexRadio.nearestURL(server: server, key: trackKey, limit: limit)) else {
            throw PlexError("bad address")
        }
        let json = try await getJSON(url, token: server.token, timeout: 20, tries: 2)
        return PlexParse.playlistItems(json).filter { $0.key != trackKey }
    }
}

// Song radio for the -FakePlex screenshots: the seed's artist first, then the rest.
struct FakeRadio: PlexRadioFetching {
    let tracks: () -> [Track]

    func nearest(server: PlexServer, trackKey: String, limit: Int) async throws -> [Track] {
        let all = tracks()
        guard let seed = all.first(where: { $0.key == trackKey }) else { return [] }
        let others = all.filter { $0.key != trackKey }
        let same = others.filter { $0.artist == seed.artist }
        let rest = others.filter { $0.artist != seed.artist }
        return Array((same + rest).prefix(limit))
    }
}
