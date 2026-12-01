import XCTest
@testable import GufyPlayer

final class SmartShuffleTests: XCTestCase {
    private let now = 1_000_000_000

    // 6 artists x 6 albums-ish: a balanced library of 36 songs.
    private func library() -> [ShuffleEntry] {
        (0..<36).map { ShuffleEntry(key: "t\($0)", artist: "A\($0 % 6)", album: "L\($0 % 12)") }
    }

    private func context(seed: UInt64 = 7) -> SmartShuffleContext {
        SmartShuffleContext(lastPlayed: [:], liked: [], now: now, seed: seed)
    }

    func testResultIsAPermutation() {
        let order = SmartShuffle.order(library(), first: nil, context: context())
        XCTAssertEqual(order.sorted(), Array(0..<36))
    }

    func testFirstSongStaysFirst() {
        let order = SmartShuffle.order(library(), first: 5, context: context())
        XCTAssertEqual(order.first, 5)
        XCTAssertEqual(order.sorted(), Array(0..<36))
    }

    func testSameSeedGivesSameOrderAndAnotherSeedDiffers() {
        let a = SmartShuffle.order(library(), first: nil, context: context(seed: 1))
        let b = SmartShuffle.order(library(), first: nil, context: context(seed: 1))
        let c = SmartShuffle.order(library(), first: nil, context: context(seed: 2))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testNoArtistTwiceInARowWhenTheLibraryIsBalanced() {
        let entries = library()
        for seed in 1...10 as ClosedRange<UInt64> {
            let order = SmartShuffle.order(entries, first: nil, context: context(seed: seed))
            for pair in zip(order, order.dropFirst()) {
                XCTAssertNotEqual(entries[pair.0].artist, entries[pair.1].artist, "seed \(seed)")
            }
        }
    }

    func testSameAlbumIsKeptApart() {
        let entries = library()
        let order = SmartShuffle.order(entries, first: nil, context: context(seed: 3))
        var close = 0
        for index in order.indices {
            for other in max(0, index - 2)..<index where entries[order[other]].album == entries[order[index]].album {
                close += 1
            }
        }
        XCTAssertLessThanOrEqual(close, 2)
    }

    func testRecentlyPlayedSongsGoLast() {
        let entries = library()
        var ctx = context()
        let recent = Set(["t0", "t7", "t14", "t21", "t28"])
        for key in recent { ctx.lastPlayed[key] = now - 3_600 }
        ctx.lastPlayed["t1"] = now - 5 * 86_400            // older than two days: not recent
        let order = SmartShuffle.order(entries, first: nil, context: ctx)
        let lastFive = Set(order.suffix(5).map { entries[$0].key })
        XCTAssertEqual(lastFive, recent)
    }

    func testLikedSongsComeEarlierOnAverage() {
        let entries = (0..<60).map { ShuffleEntry(key: "t\($0)", artist: "A\($0)", album: "L\($0)") }
        let liked = Set((0..<10).map { "t\($0)" })
        var total = 0
        let seeds = 40
        for seed in 1...seeds {
            var ctx = context(seed: UInt64(seed))
            ctx.liked = liked
            let order = SmartShuffle.order(entries, first: nil, context: ctx)
            for (place, index) in order.enumerated() where liked.contains(entries[index].key) { total += place }
        }
        let average = Double(total) / Double(seeds * 10)
        XCTAssertLessThan(average, 29.5)     // an unweighted shuffle averages 29.5
    }

    func testEmptyAndSingle() {
        XCTAssertEqual(SmartShuffle.order([], first: nil, context: context()), [])
        let one = [ShuffleEntry(key: "a", artist: "x", album: "y")]
        XCTAssertEqual(SmartShuffle.order(one, first: 0, context: context()), [0])
    }

    func testOneArtistLibraryStillReturnsEverything() {
        let entries = (0..<10).map { ShuffleEntry(key: "t\($0)", artist: "Same", album: "Same") }
        XCTAssertEqual(SmartShuffle.order(entries, first: nil, context: context()).sorted(), Array(0..<10))
    }
}
