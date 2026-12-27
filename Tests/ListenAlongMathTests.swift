import XCTest
@testable import GufyPlayer

// Batch 9c: pins ListenAlongMath.
final class ListenAlongMathTests: XCTestCase {
    func testClockOffset() {
        XCTAssertEqual(ListenAlongMath.clockOffset(sentMs: 1000, receivedMs: 1200, serverMs: 50_000), 48_900)
        XCTAssertEqual(ListenAlongMath.clockOffset(sentMs: 5000, receivedMs: 5000, serverMs: 5000), 0)
        XCTAssertEqual(ListenAlongMath.clockOffset(sentMs: 100_000, receivedMs: 100_400, serverMs: 90_000), -10_200)
    }

    // A host at 1.25x moves 12.5 s of song in 10 s; a paused one stays where it was.
    func testHostPositionAtAnotherSpeed() {
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 30_000, atMs: 100_000, playing: true, offsetMs: 48_900, nowMs: 61_100, speed: 1.25), 42.5, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 30_000, atMs: 100_000, playing: false, offsetMs: 48_900, nowMs: 61_100, speed: 1.25), 30.0, accuracy: 1e-9)
    }

    func testHostPosition() {
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 30_000, atMs: 100_000, playing: true, offsetMs: 48_900, nowMs: 51_600), 30.5, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 30_000, atMs: 100_000, playing: false, offsetMs: 48_900, nowMs: 51_600), 30.0, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 30_000, atMs: 100_000, playing: true, offsetMs: 48_900, nowMs: 50_000), 30.0, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.hostPosition(positionMs: 0, atMs: 10_000, playing: true, offsetMs: 0, nowMs: 12_250), 2.25, accuracy: 1e-9)
    }

    func testNeedsSeek() {
        XCTAssertFalse(ListenAlongMath.needsSeek(mine: 10, host: 10.5, secondsSinceLastSeek: 20))
        XCTAssertTrue(ListenAlongMath.needsSeek(mine: 10, host: 11, secondsSinceLastSeek: 20))
        XCTAssertFalse(ListenAlongMath.needsSeek(mine: 10, host: 11, secondsSinceLastSeek: 3))
        XCTAssertTrue(ListenAlongMath.needsSeek(mine: 12, host: 10.9, secondsSinceLastSeek: 6))
        XCTAssertFalse(ListenAlongMath.needsSeek(mine: 10, host: 10.75, secondsSinceLastSeek: 20))
    }

    func testBeatDelay() {
        let fast = BeatGrid.even(bpm: 120, duration: 60)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: fast, now: 10.1), 0.4, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: fast, now: 10.0), 0.5, accuracy: 1e-9)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: BeatGrid.even(bpm: 30, duration: 60), now: 10.1), 0)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: BeatGrid(beats: [1, 2, 3], downbeats: [1]), now: 1.5), 0)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: nil, now: 1.5), 0)
        XCTAssertEqual(ListenAlongMath.beatDelay(grid: fast, now: 70), 0) // past the last beat
    }

    func testFreshReactions() {
        func line(_ id: Int, _ from: String, _ kind: String, _ text: String, _ at: Int64) -> TogetherLine {
            TogetherLine(id: id, from: from, kind: kind, text: text, song: nil, atMs: at)
        }
        let lines = [
            line(1, "ana", "react", "fire", 95_000),   // fresh
            line(2, "Me", "react", "love", 99_000),    // mine (case-blind)
            line(3, "ana", "chat", "fire", 99_000),    // not a reaction
            line(4, "bo", "react", "clap", 89_999),    // 10.001 s old
            line(5, "bo", "react", "party", 99_000),   // not one of the six
            line(6, "bo", "react", "wow", 90_000),     // exactly 10 s old: kept
        ]
        let got = ListenAlongMath.freshReactions(lines: lines, me: "me", nowServerMs: 100_000)
        XCTAssertEqual(got.map(\.id), [1, 6])
        XCTAssertEqual(got.map(\.reaction), [.fire, .wow])
    }
}
