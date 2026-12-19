import Foundation

// Smart next song (2026-12-19). Picks the song that fits best after the one playing: by sound, key, tempo,
// energy, era and genre, and by what the listener does (skips, replays, likes, what played lately). Used by
// Autoplay (the queue ran out: keep going) and by the playlist page's Shuffle button (a whole order of best fits).
// Pure; safe off the main thread. Pinned by NextSongTests.
//
// Rules that must always hold:
// - Lower score = better fit. `score` never uses randomness; the same inputs always give the same number.
// - `pick` never answers the current song or a key in `context.avoid`; nil when nothing is left.
// - `pick` with jitter 0 answers the lowest score; equal scores keep their order in `pool`.
// - `order` answers a permutation of 0..<pool.count (every index once); `first`, when given and valid, is first.
// - The same context (including seed) always gives the same pick and the same order.

// What the pick knows about one song.
struct NextSongCandidate: Equatable, Sendable {
    let key: String          // Track.key
    let artist: String       // the song's own artist (Track.shownArtist)
    let album: String        // Track.albumKey ("" when unknown)
    let genre: String        // "" when unknown
    let year: Int?           // nil or 0 when unknown
    let traits: SongTraits?  // nil when the server has not analysed the song

    init(key: String, artist: String, album: String, genre: String, year: Int?, traits: SongTraits?) {
        self.key = key
        self.artist = artist
        self.album = album
        self.genre = genre
        self.year = year
        self.traits = traits
    }

    init(track: Track, traits: SongTraits?) {
        self.init(key: track.key, artist: track.shownArtist, album: track.albumKey, genre: track.genre,
                  year: track.year, traits: traits)
    }
}

// What the listener did with one song (see SongHabits.swift for when these count).
struct SongHabit: Codable, Equatable, Sendable {
    var skips: Int = 0
    var replays: Int = 0
}

// What the pick knows about the listener and the queue.
struct NextSongContext: Sendable {
    var lastPlayed: [String: Int] = [:]    // song key -> seconds since 1970 of its last counted play (0 = never)
    var habits: [String: SongHabit] = [:]  // song key -> skips and replays
    var liked: Set<String> = []
    var avoid: Set<String> = []            // keys already in the queue (played or coming); `pick` never answers them
    var recentArtists: [String] = []       // own artists of the last songs, newest last (the current song included)
    var now: Int = 0                       // seconds since 1970
    var spread: TraitSpread = TraitSpread()
    var jitter: Double = 0                 // 0 = always the best fit; > 0 adds seeded noise in 0..<jitter per song
    var seed: UInt64 = 0
}

enum NextSong {
    // Weights and limits (all pinned by NextSongTests).
    static let soundWeight = 0.5          // x min(soundDistance, soundCap)
    static let soundCap = 4.0
    static let unknownSound = 1.0         // either side has no traits
    static let unknownEnergy = 0.4
    static let unknownEra = 0.5           // either year missing or 0
    static let eraCapYears = 20
    static let sameGenreBonus = 0.5
    static let artistRepeat = 1.0         // the artist is among the last `artistWindow` recent artists
    static let artistWindow = 3
    static let sameAlbum = 1.0
    static let playedVeryLately = 2.0     // counted play less than 2 days ago
    static let playedLately = 0.5         // counted play less than 14 days ago
    static let skipCost = 0.4             // per skip, at most `habitCap` of them
    static let replayGain = 0.3           // per replay, at most `habitCap`
    static let habitCap = 5
    static let likedGain = 0.3
    static let chainLimit = 200           // `order` fits this many songs one by one; the rest follow in a seeded shuffle
    static let autoplayJitter = 0.15      // what Autoplay and Shuffle use, so the same start does not always give the same songs

    // How badly `song` fits after `current`; lower is better. The sum of:
    //   sound   both traits: 0.5 * min(SimilarSongs.soundDistance, 4); else 1.0
    //   key     KeyMatch.distance (0 same, 0.2 relative, 0.4 fifth, 1 other, 0.5 unknown)
    //   tempo   6 * min(TempoMatch.gap, 0.25) (half and double time count as the same; unknown gap 0.08 -> 0.48)
    //   energy  both traits: 2 * |energy difference|; else 0.4
    //   era     both years > 0: min(|year difference|, 20) / 10; else 0.5
    //   genre   -0.5 when both are non-empty and equal (case-insensitive); else 0
    //   artist  +1.0 when the song's artist (case-insensitive) is among the last 3 of context.recentArtists
    //   album   +1.0 when the song's album is non-empty and the same as the current song's
    //   played  +2.0 when its last counted play is under 2 days ago, +0.5 under 14 days, else 0
    //   habits  +0.4 * min(skips, 5) - 0.3 * min(replays, 5)
    //   liked   -0.3
    // Examples (same sound, C major, 120 BPM, -12 LUFS, 1985, Rock as the current song; artist not recent):
    //   the same song by another artist, genre "rock"          -> -0.5
    //   A minor (relative), 126 BPM, -18 LUFS, 2005, Jazz       -> 0.2 + 0.3 + 0.5 + 2.0 = 3.0
    //   no traits, no year, no genre                           -> 1.0 + 0.5 + 0.48 + 0.4 + 0.5 = 2.88
    static func score(_ song: NextSongCandidate, after current: NextSongCandidate, context: NextSongContext) -> Double {
        fitScore(song, after: current, context: context, recent: recentWindow(context.recentArtists))
            + listenerScore(song, context: context)
    }

    // The key of the best-fitting song after `current`, or nil when every song is the current one or avoided.
    // With jitter > 0 each eligible song (in pool order) gets one draw from SeededGenerator(seed: context.seed),
    // scaled to 0..<jitter, added to its score.
    static func pick(after current: NextSongCandidate, pool: [NextSongCandidate], context: NextSongContext) -> String? {
        var rng = SeededGenerator(seed: context.seed)
        let recent = recentWindow(context.recentArtists)
        var best: (key: String, score: Double)?
        for song in pool where song.key != current.key && !context.avoid.contains(song.key) {
            let value = fitScore(song, after: current, context: context, recent: recent)
                + listenerScore(song, context: context) + noise(context.jitter, &rng)
            if best == nil || value < best!.score { best = (song.key, value) }
        }
        return best?.key
    }

    // A whole play order for `pool` (the Shuffle button): indices into `pool`.
    // 1. The first song is `first` when it is a valid index; else the song with the lowest listener score
    //    (played + habits + liked, plus one jitter draw per song in pool order); ties keep pool order.
    // 2. Then, up to `chainLimit` songs in all, each next song is the best `score` after the previous one among the
    //    songs not placed yet (one jitter draw per remaining song per step, in pool order; ties keep pool order).
    //    recentArtists starts as context.recentArtists + the first song's artist and grows with each song placed.
    //    `context.avoid` is ignored here: every song in the pool is placed.
    // 3. Songs past `chainLimit` follow in a seeded shuffle (Fisher-Yates with the same generator).
    static func order(_ pool: [NextSongCandidate], first: Int?, context: NextSongContext) -> [Int] {
        guard !pool.isEmpty else { return [] }
        var rng = SeededGenerator(seed: context.seed)
        var left = Array(pool.indices)
        var start: Int
        if let first, pool.indices.contains(first) {
            start = first
        } else {
            start = left[0]
            var bestValue = Double.infinity
            for index in left {
                let value = listenerScore(pool[index], context: context) + noise(context.jitter, &rng)
                if value < bestValue { bestValue = value; start = index }
            }
        }
        left.removeAll { $0 == start }
        var answer = [start]
        var artists = context.recentArtists + [pool[start].artist]
        while !left.isEmpty && answer.count < chainLimit {
            let current = pool[answer[answer.count - 1]]
            let recent = recentWindow(artists)
            var bestSpot = 0
            var bestValue = Double.infinity
            for (spot, index) in left.enumerated() {
                let song = pool[index]
                let value = fitScore(song, after: current, context: context, recent: recent)
                    + listenerScore(song, context: context) + noise(context.jitter, &rng)
                if value < bestValue { bestValue = value; bestSpot = spot }
            }
            let chosen = left.remove(at: bestSpot)
            answer.append(chosen)
            artists.append(pool[chosen].artist)
        }
        if left.count > 1 {
            for i in stride(from: left.count - 1, to: 0, by: -1) {
                let j = Int(rng.next() % UInt64(i + 1))
                left.swapAt(i, j)
            }
        }
        return answer + left
    }

    // MARK: parts of the score

    private static func recentWindow(_ artists: [String]) -> Set<String> {
        Set(artists.suffix(artistWindow).map { $0.lowercased() })
    }

    private static func noise(_ jitter: Double, _ rng: inout SeededGenerator) -> Double {
        jitter > 0 ? Double.random(in: 0..<1, using: &rng) * jitter : 0
    }

    // How the two songs fit together (sound, key, tempo, energy, era, genre, artist, album).
    private static func fitScore(_ song: NextSongCandidate, after current: NextSongCandidate,
                                 context: NextSongContext, recent: Set<String>) -> Double {
        var total = 0.0
        if let a = current.traits, let b = song.traits {
            total += soundWeight * min(SimilarSongs.soundDistance(a, b, spread: context.spread), soundCap)
            total += 2 * abs(a.energy - b.energy)
        } else {
            total += unknownSound + unknownEnergy
        }
        total += KeyMatch.distance(current.traits?.key, song.traits?.key)
        total += 6 * min(TempoMatch.gap(current.traits?.bpm, song.traits?.bpm), 0.25)
        if let a = current.year, let b = song.year, a > 0, b > 0 {
            total += Double(min(abs(a - b), eraCapYears)) / 10
        } else {
            total += unknownEra
        }
        if !current.genre.isEmpty && current.genre.lowercased() == song.genre.lowercased() { total -= sameGenreBonus }
        if recent.contains(song.artist.lowercased()) { total += artistRepeat }
        if !song.album.isEmpty && song.album == current.album { total += sameAlbum }
        return total
    }

    // What the listener did with the song (played lately, skips, replays, liked); the same whatever plays now.
    private static func listenerScore(_ song: NextSongCandidate, context: NextSongContext) -> Double {
        var total = 0.0
        if let at = context.lastPlayed[song.key], at > 0 {
            let age = context.now - at
            if age < 2 * 86_400 { total += playedVeryLately } else if age < 14 * 86_400 { total += playedLately }
        }
        if let habit = context.habits[song.key] {
            total += skipCost * Double(min(max(habit.skips, 0), habitCap))
            total -= replayGain * Double(min(max(habit.replays, 0), habitCap))
        }
        if context.liked.contains(song.key) { total -= likedGain }
        return total
    }
}

// Settings > Playback > Autoplay: when the queue ends, keep going with the best-fitting next song. On by default.
enum AutoplaySetting {
    static let key = "playback.autoplay"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
