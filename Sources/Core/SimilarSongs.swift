import Foundation

// Batch 5 contract: "More like this". Songs that sound like the seed, by the same sound fingerprint the desktop
// engine uses (similar.rs: distance and Spread, ported 1:1), plus key, tempo and genre. Pure; safe off the main
// thread. Pinned by SimilarSongsTests.

// How far each feature spreads across the library, so no one feature outweighs the others (similar.rs Spread).
// Only songs with level > 0.0001 count; loudness is compared as ln(level). Each spread is the population standard
// deviation, at least 0.001; with fewer than 2 songs every spread is 1.
struct TraitSpread: Equatable, Sendable {
    var level: Double = 1
    var low: Double = 1
    var mid: Double = 1
    var high: Double = 1
    var zcr: Double = 1

    static func of(_ traits: [SongTraits]) -> TraitSpread {
        let rows = traits.filter { $0.level > 0.0001 }.map { [log($0.level), $0.low, $0.mid, $0.high, $0.zcr] }
        guard rows.count >= 2 else { return TraitSpread() }
        func deviation(_ column: Int) -> Double {
            let mean = rows.reduce(0) { $0 + $1[column] } / Double(rows.count)
            let variance = rows.reduce(0) { $0 + ($1[column] - mean) * ($1[column] - mean) } / Double(rows.count)
            return max(variance.squareRoot(), 0.001)
        }
        return TraitSpread(level: deviation(0), low: deviation(1), mid: deviation(2), high: deviation(3), zcr: deviation(4))
    }
}

enum SimilarSongs {
    // similar.rs distance: the Euclidean length of the five feature differences, each divided by its spread
    // (level as ln(max(level, 0.0001))). 0 for identical songs.
    static func soundDistance(_ a: SongTraits, _ b: SongTraits, spread: TraitSpread) -> Double {
        let level = (log(max(a.level, 0.0001)) - log(max(b.level, 0.0001))) / spread.level
        let low = (a.low - b.low) / spread.low
        let mid = (a.mid - b.mid) / spread.mid
        let high = (a.high - b.high) / spread.high
        let zcr = (a.zcr - b.zcr) / spread.zcr
        return (level * level + low * low + mid * mid + high * high + zcr * zcr).squareRoot()
    }

    // How unlike the seed a song is; smaller is closer:
    //   soundDistance + KeyMatch.distance + 6 * min(TempoMatch.gap, 0.25) - (0.5 when both genres are non-empty and
    //   equal, compared case-insensitively)
    static func score(seed: SetCandidate, song: SetCandidate, spread: TraitSpread) -> Double {
        let sameGenre = !seed.genre.isEmpty && seed.genre.lowercased() == song.genre.lowercased()
        return soundDistance(seed.traits, song.traits, spread: spread)
            + KeyMatch.distance(seed.traits.key, song.traits.key)
            + 6 * min(TempoMatch.gap(seed.traits.bpm, song.traits.bpm), 0.25)
            - (sameGenre ? 0.5 : 0)
    }

    // The ids of up to `limit` songs most like `seed`, closest first. The seed itself is never in the answer.
    //
    // Rules that must always hold:
    // - Sorted by score ascending; equal scores keep their order in `pool`. No id twice.
    // - At most 2 songs by the seed's own artist and at most 3 by any other artist (artists compared
    //   case-insensitively); a song over its artist's cap is skipped and the next one is taken.
    static func moreLikeThis(seed: SetCandidate, pool: [SetCandidate], spread: TraitSpread, limit: Int = 50) -> [String] {
        let ranked = pool.enumerated()
            .filter { $0.element.id != seed.id }
            .map { (offset: $0.offset, id: $0.element.id, artist: $0.element.artist.lowercased(),
                    score: score(seed: seed, song: $0.element, spread: spread)) }
            .sorted { $0.score != $1.score ? $0.score < $1.score : $0.offset < $1.offset }
        let seedArtist = seed.artist.lowercased()
        var perArtist: [String: Int] = [:]
        var seen: Set<String> = []
        var answer: [String] = []
        for song in ranked where answer.count < limit {
            let cap = song.artist == seedArtist ? 2 : 3
            guard perArtist[song.artist, default: 0] < cap, seen.insert(song.id).inserted else { continue }
            perArtist[song.artist, default: 0] += 1
            answer.append(song.id)
        }
        return answer
    }
}
