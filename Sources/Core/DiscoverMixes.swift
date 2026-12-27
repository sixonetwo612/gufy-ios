import Foundation

// The "Discover" and "Daily mix" mixes (after the desktop's home.rs). Plain local maths: the same library,
// history and date always give the same songs in the same order.
extension MixMath {
    static let freshCap = 50              // most songs in Discover and Daily mix
    static let freshMinimum = 10          // fewer songs than this: the mix is not shown
    static let perArtist = 3              // Discover: songs by one artist, while there are enough others
    static let likedRating = 8.0          // a Plex rating of 4 stars or more counts as liked
    private static let favouriteCount = 12

    // How many songs a mix needs to be shown on Home.
    static func shownMinimum(_ id: String) -> Int {
        id == "discover" || id == "daily" ? freshMinimum : 1
    }

    // Discover and Daily mix always keep their own names: their songs change on another schedule than the
    // weekly AI text, so a name it made up would soon not fit.
    static func keepsOwnName(_ id: String) -> Bool {
        id == "discover" || id == "daily"
    }

    // The name to show: the AI's fun name when there is one, else the mix's title.
    static func shownName(id: String, title: String, aiNames: [String: String]) -> String {
        keepsOwnName(id) ? title : aiNames[id] ?? title
    }

    // The local day number of the first day of this week (the calendar says which day starts a week).
    static func week(_ date: Date, calendar: Calendar) -> Int {
        let into = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        return CoverOfDay.day(date, calendar: calendar) - into
    }

    static func weekdayName(_ weekday: Int) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][(weekday + 6) % 7]
    }

    // What both mixes need to know about one song.
    private struct Seen {
        let track: Track
        let artist: String      // the first artist it names, "" when unknown
        let plays: Int
        let liked: Bool
    }

    private static func look(_ tracks: [Track], usage: [String: TrackUsage], likes: [String: Bool]) -> [Seen] {
        var names: [String: String] = [:]   // each artist credit is only taken apart once
        return tracks.map { track in
            let credit = track.shownArtist
            let artist = names[credit] ?? SuggestLess.firstArtist(credit)
            names[credit] = artist
            return Seen(track: track, artist: artist, plays: plays(track, usage: usage),
                        liked: likes[track.key] ?? ((track.userRating ?? 0) >= likedRating))
        }
    }

    // The artists played and liked most.
    private static func favourites(_ songs: [Seen]) -> Set<String> {
        var weight: [String: Int] = [:]
        for song in songs where !song.artist.isEmpty {
            let value = song.plays * 4 + (song.liked ? 3 : 0)
            if value > 0 { weight[song.artist, default: 0] += value }
        }
        let top = weight.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return Set(top.prefix(favouriteCount).map { $0.key })
    }

    // Songs in a shuffled order that only depends on the seed; `bonus` moves a song up.
    private static func shuffled(_ songs: [Seen], seed: String, bonus: (Seen) -> Double) -> [Seen] {
        songs.map { song -> (Double, Seen) in
            let random = Double(CoverOfDay.hash("\(seed)|\(song.track.key)") >> 11) / 9_007_199_254_740_992
            return (random + bonus(song), song)
        }
        .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.track.key < $1.1.track.key }
        .map { $0.1 }
    }

    // Takes songs in order: one upload of each song, none held back, and (with a limit) only so many
    // per artist unless there are not enough others.
    private static func take(_ songs: [Seen], count: Int, artistLimit: Int?, held: Set<String>,
                             used: inout Set<String>) -> [Seen] {
        var result: [Seen] = []
        var waiting: [Seen] = []
        var byArtist: [String: Int] = [:]
        func add(_ song: Seen) -> Bool {
            let key = SuggestLess.key(for: song.track)
            guard !held.contains(key), used.insert(key).inserted else { return false }
            result.append(song)
            return true
        }
        for song in songs {
            if result.count >= count { break }
            if let limit = artistLimit, !song.artist.isEmpty, byArtist[song.artist, default: 0] >= limit {
                waiting.append(song)
            } else if add(song) {
                byArtist[song.artist, default: 0] += 1
            }
        }
        for song in waiting {
            if result.count >= count { break }
            _ = add(song)
        }
        return result
    }

    // Reorders so that one artist does not play twice in a row, whenever that is possible.
    private static func spaced(_ songs: [Seen]) -> [Seen] {
        var left = songs
        var result: [Seen] = []
        var counts: [String: Int] = [:]
        for song in songs where !song.artist.isEmpty { counts[song.artist, default: 0] += 1 }
        while !left.isEmpty {
            let last = result.last?.artist ?? ""
            // An artist with half or more of what is left has to go now, or would end up back to back.
            let crowded = counts.first { $0.value * 2 > left.count && $0.key != last }?.key
            let index = left.firstIndex { song in
                if let crowded = crowded { return song.artist == crowded }
                return song.artist.isEmpty || song.artist != last
            } ?? 0
            let song = left.remove(at: index)
            if !song.artist.isEmpty { counts[song.artist, default: 0] -= 1 }
            result.append(song)
        }
        return result
    }

    // Discover: songs never played and not liked, favourite artists more often, new every week.
    // Only "never suggest" is left out here, so the week's list stays put; "suggest less" is applied when shown.
    static func discover(tracks: [Track], usage: [String: TrackUsage], likes: [String: Bool], date: Date,
                         calendar: Calendar, suggest: SuggestLess) -> [String] {
        let songs = look(tracks, usage: usage, likes: likes)
        let favourite = favourites(songs)
        let fresh = songs.filter { $0.plays == 0 && !$0.liked }
        let order = shuffled(fresh, seed: "discover \(week(date, calendar: calendar))") {
            favourite.contains($0.artist) ? 0.6 : 0
        }
        let held = Set(suggest.entries.filter { $0.level == .never }.map { $0.key })
        var used: Set<String> = []
        return take(order, count: freshCap, artistLimit: perArtist, held: held, used: &used).map { $0.track.key }
    }

    // Daily mix: songs you play and like, with about 1 in 5 you hardly know, new at local midnight.
    static func dailyMix(tracks: [Track], usage: [String: TrackUsage], likes: [String: Bool], date: Date,
                         calendar: Calendar, suggest: SuggestLess) -> [String] {
        let songs = look(tracks, usage: usage, likes: likes)
        let favourite = favourites(songs)
        let seed = "daily \(CoverOfDay.day(date, calendar: calendar))"
        let today = SuggestLess.day(of: date, timeZone: calendar.timeZone)
        let held = Set(suggest.entries.map { $0.key }.filter { suggest.isHeldBack($0, day: today) })
        var used: Set<String> = []

        let known = songs.filter { $0.liked || $0.plays >= 2 }
        let rare = songs.filter { !$0.liked && $0.plays < 2 }
        // Hardly any history: a random pick from the whole library.
        if known.count + rare.filter({ favourite.contains($0.artist) }).count < 12 {
            let all = shuffled(songs, seed: seed) { _ in 0 }
            return spaced(take(all, count: freshCap, artistLimit: nil, held: held, used: &used)).map { $0.track.key }
        }

        let familiarOrder = shuffled(known, seed: seed) {
            0.35 * log(Double($0.plays) + 1) + ($0.liked ? 0.4 : 0)
        }
        var familiar = take(familiarOrder, count: freshCap, artistLimit: nil, held: held, used: &used)
        let wanted = familiar.count >= 40 ? 10 : max((familiar.count + 2) / 4, freshMinimum - familiar.count)
        // Favourite artists' songs come before everyone else's.
        let rareOrder = shuffled(rare, seed: seed) { favourite.contains($0.artist) ? 1 : 0 }
        let new = take(rareOrder, count: wanted, artistLimit: nil, held: held, used: &used)
        familiar = Array(familiar.prefix(freshCap - new.count))

        // The less known songs are spread through the list.
        var mixed = familiar
        let gap = max(1, (familiar.count + new.count) / max(new.count, 1))
        for (n, song) in new.enumerated() {
            mixed.insert(song, at: min(mixed.count, n * gap + gap - 1))
        }
        return spaced(mixed).map { $0.track.key }
    }
}
