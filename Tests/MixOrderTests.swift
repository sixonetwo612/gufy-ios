import XCTest
@testable import GufyPlayer

// Batch 5 contract: Smooth order and Build a set (Sources/Core/MixOrder.swift).
final class MixOrderTests: XCTestCase {
    private func t(_ bpm: Double?, _ key: Int?, lufs: Double = -18) -> SongTraits { SongTraitsTests.t(bpm, key, lufs: lufs) }

    private func song(_ id: String, _ artist: String, _ traits: SongTraits, seconds: Double = 200, genre: String = "") -> SetCandidate {
        SetCandidate(id: id, artist: artist, genre: genre, seconds: seconds, traits: traits)
    }

    func testCostExamples() {
        XCTAssertEqual(MixOrder.cost(t(120, 0), t(120, 0)), 0, accuracy: 1e-9)
        XCTAssertEqual(MixOrder.cost(t(120, 0), t(126, 0)), 0.2, accuracy: 1e-9)
        XCTAssertEqual(MixOrder.cost(t(120, 0), t(120, 7)), 0.4, accuracy: 1e-9)
        XCTAssertEqual(MixOrder.cost(t(120, 0), t(140, 6)), 1 + 4.0 / 6, accuracy: 1e-9)
        XCTAssertEqual(MixOrder.cost(t(120, 0), t(170, 0)), 1.0, accuracy: 1e-9)          // tempo part capped at 0.25
        XCTAssertEqual(MixOrder.cost(t(120, 0, lufs: -18), t(120, 0, lufs: -6)), 0.25, accuracy: 1e-9)
        XCTAssertEqual(MixOrder.cost(nil, t(120, 0)), 1.5)
        XCTAssertEqual(MixOrder.cost(t(120, 0), nil), 1.5)
        XCTAssertEqual(MixOrder.cost(t(97, 3), t(131, 20)), MixOrder.cost(t(131, 20), t(97, 3)), accuracy: 1e-12)
    }

    func testSmoothOrderFindsTheGentlestChain() {
        // After a 120 bpm C song: 121 C (same key), then 130 G (a fifth), then 140 F sharp. Checked against every order.
        let order = MixOrder.smoothOrder(anchor: t(120, 0), songs: [t(140, 6), t(121, 0), t(130, 7)])
        XCTAssertEqual(order, [1, 2, 0])
    }

    func testAnAlreadySmoothQueueStaysAsItIs() {
        let songs: [SongTraits?] = [t(121, 0), t(130, 7), t(140, 6)]
        XCTAssertEqual(MixOrder.smoothOrder(anchor: t(120, 0), songs: songs), [0, 1, 2])
        XCTAssertEqual(MixOrder.smoothOrder(anchor: nil, songs: []), [])
        XCTAssertEqual(MixOrder.smoothOrder(anchor: t(120, 0), songs: [t(140, 6)]), [0])
        XCTAssertEqual(MixOrder.smoothOrder(anchor: t(120, 0), songs: [nil, nil]), [0, 1])
    }

    func testSongsWithoutTraitsGoLastInTheirOwnOrder() {
        let songs: [SongTraits?] = [nil, t(140, 6), nil, t(121, 0)]
        XCTAssertEqual(MixOrder.smoothOrder(anchor: t(120, 0), songs: songs), [3, 1, 0, 2])
    }

    func testWithoutAnAnchorTheFirstKnownSongStaysFirst() {
        let songs: [SongTraits?] = [t(120, 0), t(140, 6), t(130, 7), t(121, 0)]
        let order = MixOrder.smoothOrder(anchor: nil, songs: songs)
        XCTAssertEqual(order.first, 0)
        XCTAssertEqual(order, [0, 3, 2, 1])
    }

    func testOnlyTheFirst300Move() {
        var songs: [SongTraits?] = (0..<310).map { t(Double(80 + ($0 * 37) % 90), ($0 * 5) % 24) }
        songs[305] = t(120, 0)
        let order = MixOrder.smoothOrder(anchor: t(120, 0), songs: songs)
        XCTAssertEqual(Array(order[300...]), Array(300..<310))
        XCTAssertEqual(Set(order), Set(0..<310))
    }

    // Many random queues: always a permutation, never rougher than before, unknowns last, same answer twice.
    func testRandomQueuesKeepTheRules() {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next(_ bound: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(bound))
        }
        for _ in 0..<200 {
            let n = next(41)
            let songs: [SongTraits?] = (0..<n).map { _ in
                next(5) == 0 ? nil : t(Double(70 + next(110)), next(25) == 24 ? nil : next(24), lufs: -24 + Double(next(18)))
            }
            let anchor: SongTraits? = next(4) == 0 ? nil : t(Double(70 + next(110)), next(24))
            let order = MixOrder.smoothOrder(anchor: anchor, songs: songs)
            XCTAssertEqual(order.sorted(), Array(0..<n))
            XCTAssertEqual(order, MixOrder.smoothOrder(anchor: anchor, songs: songs))
            let known = (0..<n).filter { songs[$0] != nil }
            let knownInOrder = order.filter { songs[$0] != nil }
            let before = MixOrder.pathCost(anchor: anchor, songs: songs, order: known)
            let after = MixOrder.pathCost(anchor: anchor, songs: songs, order: knownInOrder)
            XCTAssertLessThanOrEqual(after, before + 1e-9)
            if order != Array(0..<n) {
                XCTAssertLessThan(after, before)
                XCTAssertEqual(Array(order.prefix(known.count)), knownInOrder)
                XCTAssertEqual(Array(order.dropFirst(known.count)), (0..<n).filter { songs[$0] == nil })
            }
        }
    }

    func testSmoothOrderOf300SongsIsQuick() {
        let songs: [SongTraits?] = (0..<300).map { t(Double(70 + ($0 * 53) % 110), ($0 * 7) % 24, lufs: -24 + Double($0 % 18)) }
        let start = Date()
        _ = MixOrder.smoothOrder(anchor: t(120, 0), songs: songs)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.0)
    }

    func testSetTargets() {
        XCTAssertEqual(SetShape.steady.target(e0: 0.5, f: 0.7), 0.5)
        XCTAssertEqual(SetShape.rise.target(e0: 0.5, f: 0.5), 0.65, accuracy: 1e-9)
        XCTAssertEqual(SetShape.rise.target(e0: 0.9, f: 1), 1)
        XCTAssertEqual(SetShape.peak.target(e0: 0.5, f: 0.5), 0.8, accuracy: 1e-9)
        XCTAssertEqual(SetShape.peak.target(e0: 0.5, f: 0), 0.5, accuracy: 1e-9)
    }

    func testBuildSetReachesTheLengthAndStops() {
        let seed = song("s", "Seed", t(120, 0))
        let pool = (0..<20).map { song("p\($0)", "Artist \($0)", t(120 + Double($0), 0)) }
        let ids = MixOrder.buildSet(seed: seed, pool: pool, minutes: 10, shape: .steady)
        XCTAssertEqual(ids, ["s", "p0", "p1"])                    // 200 + 200 + 200 = 600 s
        let unknownLength = (0..<20).map { song("q\($0)", "Artist \($0)", t(120, 0), seconds: 0) }
        XCTAssertEqual(MixOrder.buildSet(seed: song("s", "Seed", t(120, 0), seconds: 0), pool: unknownLength, minutes: 10, shape: .steady).count, 3)
    }

    func testBuildSetKeepsAnArtistApartUnlessNothingElseIsLeft() {
        let seed = song("s", "Alpha", t(120, 0))
        let sameArtist = song("a1", "alpha", t(120, 0))           // a perfect match, but the same artist
        let other = song("b1", "Beta", t(132, 6))
        XCTAssertEqual(MixOrder.buildSet(seed: seed, pool: [sameArtist, other], minutes: 5, shape: .steady), ["s", "b1"])
        XCTAssertEqual(MixOrder.buildSet(seed: seed, pool: [sameArtist], minutes: 5, shape: .steady), ["s", "a1"])
    }

    func testBuildSetNeverRepeatsAndStopsWhenThePoolRunsOut() {
        let seed = song("s", "Seed", t(120, 0))
        let pool = [song("s", "Seed", t(120, 0)), song("x", "X", t(124, 7)), song("y", "Y", t(118, 21)), song("x", "X", t(124, 7))]
        let ids = MixOrder.buildSet(seed: seed, pool: pool, minutes: 60, shape: .peak)
        XCTAssertEqual(ids.first, "s")
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(ids), ["s", "x", "y"])
    }

    func testBuildSetFollowsTheEnergyTarget() {
        let seed = song("s", "Seed", t(120, 0, lufs: -18))      // energy 0.5
        let loud = song("loud", "L", t(120, 0, lufs: -9))
        let even = song("even", "E", t(120, 0, lufs: -18))
        XCTAssertEqual(MixOrder.buildSet(seed: seed, pool: [loud, even], minutes: 5, shape: .steady), ["s", "even"])
    }
}
