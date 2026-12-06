import XCTest
@testable import GufyPlayer

// Batch 5 contract: More like this (Sources/Core/SimilarSongs.swift), ported from the desktop's similar.rs.
final class SimilarSongsTests: XCTestCase {
    private func f(_ level: Double, _ low: Double, _ mid: Double, _ high: Double, _ zcr: Double,
                   bpm: Double? = 120, key: Int? = 0) -> SongTraits {
        SongTraits(bpm: bpm, key: key, level: level, low: low, mid: mid, high: high, zcr: zcr, lufs: nil)
    }

    private func song(_ id: String, _ artist: String, _ traits: SongTraits, genre: String = "") -> SetCandidate {
        SetCandidate(id: id, artist: artist, genre: genre, seconds: 200, traits: traits)
    }

    func testSpread() {
        XCTAssertEqual(TraitSpread.of([]), TraitSpread())
        XCTAssertEqual(TraitSpread.of([f(0.2, 0.1, 0.1, 0.1, 0.1)]), TraitSpread())
        let spread = TraitSpread.of([f(1, 0.2, 0.3, 0.1, 0.1), f(exp(1), 0.4, 0.3, 0.1, 0.1), f(0, 9, 9, 9, 9)])  // level 0 is left out
        XCTAssertEqual(spread.level, 0.5, accuracy: 1e-9)
        XCTAssertEqual(spread.low, 0.1, accuracy: 1e-9)
        XCTAssertEqual(spread.mid, 0.001, accuracy: 1e-12)
    }

    // The desktop's own test: identical songs are closest, a warm song is nearer a warm one than a bright one.
    func testSoundDistanceMatchesTheDesktop() {
        let warm = f(0.2, 0.6, 0.3, 0.1, 0.05)
        let similar = f(0.21, 0.58, 0.31, 0.11, 0.06)
        let bright = f(0.2, 0.05, 0.25, 0.7, 0.3)
        let spread = TraitSpread.of([warm, similar, bright])
        XCTAssertEqual(SimilarSongs.soundDistance(warm, warm, spread: spread), 0)
        XCTAssertLessThan(SimilarSongs.soundDistance(warm, similar, spread: spread), SimilarSongs.soundDistance(warm, bright, spread: spread))
        XCTAssertEqual(SimilarSongs.soundDistance(f(1, 0, 0, 0, 0), f(exp(2), 0, 0, 0.3, 0), spread: TraitSpread()),
                       (4 + 0.09).squareRoot(), accuracy: 1e-9)
    }

    func testScoreAddsKeyTempoAndGenre() {
        let base = f(0.2, 0.5, 0.3, 0.2, 0.05)
        let seed = song("s", "A", base, genre: "House")
        let spread = TraitSpread()
        XCTAssertEqual(SimilarSongs.score(seed: seed, song: song("x", "B", base), spread: spread), 0, accuracy: 1e-9)
        XCTAssertEqual(SimilarSongs.score(seed: seed, song: song("x", "B", base, genre: "house"), spread: spread), -0.5, accuracy: 1e-9)
        XCTAssertEqual(SimilarSongs.score(seed: seed, song: song("x", "B", f(0.2, 0.5, 0.3, 0.2, 0.05, bpm: 126, key: 7)), spread: spread),
                       0.4 + 0.3, accuracy: 1e-9)
        XCTAssertEqual(SimilarSongs.score(seed: song("s", "A", base), song: song("x", "B", base), spread: spread), 0, accuracy: 1e-9)
    }

    func testMoreLikeThisRanksCapsArtistsAndLeavesOutTheSeed() {
        let base = f(0.2, 0.5, 0.3, 0.2, 0.05)
        let seed = song("s", "Seed", base)
        var pool = [song("s", "Seed", base)]
        pool += (0..<4).map { song("own\($0)", "SEED", base) }                       // the seed's artist: 2 at most
        pool += (0..<5).map { song("y\($0)", "Y", base) }                            // any other artist: 3 at most
        pool.append(song("far", "Z", f(0.2, 0.1, 0.2, 0.7, 0.3, bpm: 90, key: 6)))
        let ids = SimilarSongs.moreLikeThis(seed: seed, pool: pool, spread: TraitSpread.of(pool.map(\.traits)))
        XCTAssertEqual(ids, ["own0", "own1", "y0", "y1", "y2", "far"])
        XCTAssertEqual(SimilarSongs.moreLikeThis(seed: seed, pool: pool, spread: TraitSpread(), limit: 3), ["own0", "own1", "y0"])
    }

    func testSameGenreComesFirstWhenTheSoundIsEqual() {
        let base = f(0.2, 0.5, 0.3, 0.2, 0.05)
        let seed = song("s", "Seed", base, genre: "Jazz")
        let pool = [song("a", "A", base, genre: "Rock"), song("b", "B", base, genre: "jazz"), song("c", "C", base)]
        XCTAssertEqual(SimilarSongs.moreLikeThis(seed: seed, pool: pool, spread: TraitSpread()), ["b", "a", "c"])
    }

    func testTwentyThousandSongsIsQuick() {
        let pool = (0..<20_000).map { n in
            song("\(n)", "Artist \(n % 900)", SongTraits.fake(id: "\(n)"), genre: n % 3 == 0 ? "Pop" : "Rock")
        }
        let start = Date()
        let spread = TraitSpread.of(pool.map(\.traits))
        let ids = SimilarSongs.moreLikeThis(seed: pool[42], pool: pool, spread: spread)
        XCTAssertEqual(ids.count, 50)
        XCTAssertFalse(ids.contains("42"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.0)
    }
}
