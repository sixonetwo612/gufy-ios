import XCTest
@testable import GufyPlayer

// Pins the smart next-song score, pick and order (Sources/Core/NextSong.swift) with fixed inputs.
final class NextSongTests: XCTestCase {
    private let now = 1_000_000_000
    private let eps = 1e-9

    // Same bands and level everywhere unless a test changes them, so the sound distance is 0.
    private func traits(bpm: Double? = 120, key: Int? = 0, lufs: Double? = -12, low: Double = 0.3) -> SongTraits {
        SongTraits(bpm: bpm, key: key, level: 0.1, low: low, mid: 0.4, high: 0.3, zcr: 0.05, lufs: lufs)
    }

    private func song(_ key: String, artist: String = "B", album: String = "LB", genre: String = "Rock",
                      year: Int? = 1985, traits: SongTraits?) -> NextSongCandidate {
        NextSongCandidate(key: key, artist: artist, album: album, genre: genre, year: year, traits: traits)
    }

    private var current: NextSongCandidate {
        song("c", artist: "A", album: "LA", genre: "Rock", year: 1985, traits: traits())
    }

    private func context(_ change: (inout NextSongContext) -> Void = { _ in }) -> NextSongContext {
        var c = NextSongContext()
        c.now = now
        c.recentArtists = ["A"]
        change(&c)
        return c
    }

    private func score(_ s: NextSongCandidate, _ c: NextSongContext? = nil) -> Double {
        NextSong.score(s, after: current, context: c ?? context())
    }

    // MARK: score

    func testPerfectNeighbourGetsOnlyTheGenreBonus() {
        XCTAssertEqual(score(song("s1", genre: "rock", traits: traits())), -0.5, accuracy: eps)
    }

    func testRelativeKeyNearTempoLowerEnergyOtherEraOtherGenre() {
        // key 0.2 + tempo 6 * 0.05 + energy 2 * |0.75 - 0.5| + era 20 / 10 + genre 0
        let s = song("s2", artist: "C", album: "LC", genre: "Jazz", year: 2005, traits: traits(bpm: 126, key: 21, lufs: -18))
        XCTAssertEqual(score(s), 3.0, accuracy: eps)
    }

    func testUnknownTraitsYearAndGenre() {
        // sound 1.0 + key 0.5 + tempo 6 * 0.08 + energy 0.4 + era 0.5
        XCTAssertEqual(score(song("s3", artist: "D", album: "LD", genre: "", year: nil, traits: nil)), 2.88, accuracy: eps)
    }

    func testSameArtistAndSameAlbumCost() {
        // -0.5 genre + 1.0 artist (case-insensitive) + 1.0 album
        XCTAssertEqual(score(song("s4", artist: "a", album: "LA", traits: traits())), 1.5, accuracy: eps)
    }

    func testArtistOnlyCountsInTheLastThree() {
        let c = context { $0.recentArtists = ["B", "X", "Y", "A"] }   // "B" is 4th from the end
        XCTAssertEqual(score(song("s", artist: "B", traits: traits()), c), -0.5, accuracy: eps)
        let d = context { $0.recentArtists = ["X", "B", "Y", "A"] }
        XCTAssertEqual(score(song("s", artist: "B", traits: traits()), d), 0.5, accuracy: eps)
    }

    func testSoundDistanceIsHalvedAndCapped() {
        // low 0.3 -> 0.7 with spread 1: distance 0.4 -> 0.2. Genre Pop: no bonus.
        XCTAssertEqual(score(song("s", genre: "Pop", traits: traits(low: 0.7))), 0.2, accuracy: eps)
        // low 0.3 -> 9.3: distance 9, capped at 4 -> 2.0
        XCTAssertEqual(score(song("s", genre: "Pop", traits: traits(low: 9.3))), 2.0, accuracy: eps)
    }

    func testTempoIsCappedAndHalfTimeCountsAsTheSame() {
        XCTAssertEqual(score(song("s", genre: "Pop", traits: traits(bpm: 170))), 1.5, accuracy: eps)
        XCTAssertEqual(score(song("s", genre: "Pop", traits: traits(bpm: 60))), 0, accuracy: eps)
    }

    func testEraIsCappedAtTwentyYears() {
        XCTAssertEqual(score(song("s", genre: "Pop", year: 1940, traits: traits())), 2.0, accuracy: eps)
        XCTAssertEqual(score(song("s", genre: "Pop", year: 1990, traits: traits())), 0.5, accuracy: eps)
        XCTAssertEqual(score(song("s", genre: "Pop", year: 0, traits: traits())), 0.5, accuracy: eps)
    }

    func testPlayedLatelySkipsReplaysAndLikes() {
        let s = song("s5", genre: "rock", traits: traits())   // -0.5 on its own
        let c = context {
            $0.lastPlayed = ["s5": now - 3600]
            $0.habits = ["s5": SongHabit(skips: 2, replays: 1)]
            $0.liked = ["s5"]
        }
        // -0.5 + 2.0 + 0.8 - 0.3 - 0.3
        XCTAssertEqual(score(s, c), 1.7, accuracy: eps)
        XCTAssertEqual(score(s, context { $0.lastPlayed = ["s5": now - 5 * 86_400] }), 0.0, accuracy: eps)
        XCTAssertEqual(score(s, context { $0.lastPlayed = ["s5": now - 20 * 86_400] }), -0.5, accuracy: eps)
        XCTAssertEqual(score(s, context { $0.habits = ["s5": SongHabit(skips: 9, replays: 0)] }), 1.5, accuracy: eps)
        XCTAssertEqual(score(s, context { $0.habits = ["s5": SongHabit(skips: 0, replays: 9)] }), -2.0, accuracy: eps)
    }

    // MARK: pick

    private var pool: [NextSongCandidate] {
        [song("s2", artist: "C", album: "LC", genre: "Jazz", year: 2005, traits: traits(bpm: 126, key: 21, lufs: -18)),  // 3.0
         song("s1", genre: "rock", traits: traits()),                                                                 // -0.5
         song("s3", artist: "D", album: "LD", genre: "", year: nil, traits: nil)]                                     // 2.88
    }

    func testPickAnswersTheBestFit() {
        XCTAssertEqual(NextSong.pick(after: current, pool: pool, context: context()), "s1")
    }

    func testPickSkipsAvoidedSongsAndTheCurrentSong() {
        XCTAssertEqual(NextSong.pick(after: current, pool: pool + [current], context: context { $0.avoid = ["s1"] }), "s3")
        XCTAssertNil(NextSong.pick(after: current, pool: [current], context: context()))
        XCTAssertNil(NextSong.pick(after: current, pool: [], context: context()))
        XCTAssertNil(NextSong.pick(after: current, pool: pool, context: context { $0.avoid = ["s1", "s2", "s3"] }))
    }

    func testEqualScoresKeepPoolOrder() {
        let twins = [song("x1", traits: traits()), song("x2", traits: traits())]
        XCTAssertEqual(NextSong.pick(after: current, pool: twins, context: context()), "x1")
        XCTAssertEqual(NextSong.pick(after: current, pool: twins.reversed(), context: context()), "x2")
    }

    func testJitterIsSeededAndSmallerThanAClearGap() {
        for seed in UInt64(0)..<50 {
            let c = context { $0.jitter = NextSong.autoplayJitter; $0.seed = seed }
            XCTAssertEqual(NextSong.pick(after: current, pool: pool, context: c), "s1")
        }
        let twins = (0..<8).map { song("x\($0)", traits: traits()) }
        let a = NextSong.pick(after: current, pool: twins, context: context { $0.jitter = 0.15; $0.seed = 3 })
        let b = NextSong.pick(after: current, pool: twins, context: context { $0.jitter = 0.15; $0.seed = 3 })
        XCTAssertEqual(a, b)
        let picks = Set((UInt64(0)..<20).compactMap {
            seed in NextSong.pick(after: current, pool: twins, context: context { $0.jitter = 0.15; $0.seed = seed })
        })
        XCTAssertGreaterThan(picks.count, 1, "jitter should spread picks over equal songs")
    }

    // MARK: order

    // Four songs that differ only in tempo (no year, no genre, other artists and albums).
    private var tempoPool: [NextSongCandidate] {
        [100.0, 115, 104, 110].enumerated().map {
            song("p\($0.offset)", artist: "R\($0.offset)", album: "L\($0.offset)", genre: "", year: nil,
                 traits: traits(bpm: $0.element))
        }
    }

    func testOrderChainsBestFitsFromTheFirstSong() {
        // after 100: 104 (gap .04) beats 110 (.10) and 115 (.15); after 104: 110 beats 115; then 115.
        XCTAssertEqual(NextSong.order(tempoPool, first: 0, context: context { $0.recentArtists = [] }), [0, 2, 3, 1])
    }

    func testOrderStartsWithTheFreshestSongWhenNoFirstIsGiven() {
        // p0 played an hour ago (+2.0): start at p1 (115), then 110, 104, and p0 last.
        let c = context { $0.recentArtists = []; $0.lastPlayed = ["p0": now - 3600] }
        XCTAssertEqual(NextSong.order(tempoPool, first: nil, context: c), [1, 3, 2, 0])
    }

    func testOrderIsAPermutationPastTheChainLimitAndSeeded() {
        let big = (0..<250).map {
            song("b\($0)", artist: "R\($0 % 17)", album: "L\($0 % 23)", genre: $0 % 2 == 0 ? "Rock" : "Pop",
                 year: 1970 + $0 % 40, traits: traits(bpm: Double(80 + $0 % 70), key: $0 % 24, lufs: -20 + Double($0 % 12)))
        }
        let c = context { $0.jitter = NextSong.autoplayJitter; $0.seed = 11 }
        let a = NextSong.order(big, first: 7, context: c)
        XCTAssertEqual(a.first, 7)
        XCTAssertEqual(a.sorted(), Array(0..<250))
        XCTAssertEqual(a, NextSong.order(big, first: 7, context: c))
        XCTAssertEqual(NextSong.order([], first: nil, context: c), [])
        XCTAssertEqual(NextSong.order(big, first: 999, context: c).sorted(), Array(0..<250))   // bad first is ignored
    }

    func testOrderOfAFiveThousandSongPlaylistIsQuick() {
        let big = (0..<5000).map {
            song("b\($0)", artist: "R\($0 % 97)", album: "L\($0 % 400)", genre: "G\($0 % 9)", year: 1960 + $0 % 60,
                 traits: traits(bpm: Double(70 + $0 % 100), key: $0 % 24, lufs: -24 + Double($0 % 18)))
        }
        let started = Date()
        let order = NextSong.order(big, first: nil, context: context { $0.jitter = 0.15; $0.seed = 5 })
        XCTAssertEqual(order.count, 5000)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10, "200 chain steps over 5000 songs should take well under 10 s (debug build)")
    }
}

final class SongHabitsTests: XCTestCase {
    func testSkipRule() {
        XCTAssertTrue(HabitRules.isSkip(played: 40, duration: 200, byUser: true))
        XCTAssertFalse(HabitRules.isSkip(played: 120, duration: 200, byUser: true))
        XCTAssertFalse(HabitRules.isSkip(played: 100, duration: 200, byUser: true))   // exactly half is not a skip
        XCTAssertTrue(HabitRules.isSkip(played: 20, duration: 0, byUser: true))
        XCTAssertFalse(HabitRules.isSkip(played: 31, duration: 0, byUser: true))
        XCTAssertFalse(HabitRules.isSkip(played: 10, duration: 200, byUser: false))
    }

    func testReplayRule() {
        let now = 1_000_000_000
        XCTAssertTrue(HabitRules.isReplay(lastPlayed: now - 3600, now: now, repeatOne: false))
        XCTAssertFalse(HabitRules.isReplay(lastPlayed: now - 4 * 3600, now: now, repeatOne: false))
        XCTAssertFalse(HabitRules.isReplay(lastPlayed: now - 3600, now: now, repeatOne: true))
        XCTAssertFalse(HabitRules.isReplay(lastPlayed: 0, now: now, repeatOne: false))
        XCTAssertFalse(HabitRules.isReplay(lastPlayed: now + 60, now: now, repeatOne: false))
    }

    func testCountsAreCappedAndRoundTrip() throws {
        var habits = SongHabits()
        for _ in 0..<25 { habits.noteSkip("a") }
        habits.noteReplay("a")
        habits.noteReplay("b")
        XCTAssertEqual(habits["a"], SongHabit(skips: 20, replays: 1))
        XCTAssertEqual(habits["b"], SongHabit(skips: 0, replays: 1))
        XCTAssertNil(habits["c"])
        let back = try JSONDecoder().decode(SongHabits.self, from: JSONEncoder().encode(habits))
        XCTAssertEqual(back, habits)
    }
}
