import XCTest
@testable import GufyPlayer
final class HeadMoveTrackerTests: XCTestCase {

    // MARK: 1. Reversal ends an up move

    func testReversalEndsAnUpMove() throws {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(5, at: 0.1))
        XCTAssertNil(t.feed(10, at: 0.2))
        let m = try XCTUnwrap(t.feed(7, at: 0.3))
        XCTAssertEqual(m.direction, 1)
        XCTAssertEqual(m.startValue, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endValue, 10, accuracy: 1e-9)
        XCTAssertEqual(m.startTime, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endTime, 0.2, accuracy: 1e-9)
        XCTAssertEqual(m.amplitude, 10, accuracy: 1e-9)
    }

    // MARK: 2. Stillness ends a move

    func testStillnessEndsAMove() throws {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(5, at: 0.1))
        XCTAssertNil(t.feed(5, at: 0.2))
        let m = try XCTUnwrap(t.feed(5, at: 0.31))
        XCTAssertEqual(m.direction, 1)
        XCTAssertEqual(m.startValue, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endValue, 5, accuracy: 1e-9)
        XCTAssertEqual(m.startTime, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endTime, 0.1, accuracy: 1e-9)
    }

    // MARK: 3. Small wobble is no move

    func testSmallWobbleIsNoMove() {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(1, at: 0.1))
        XCTAssertNil(t.feed(1.5, at: 0.2))
        XCTAssertNil(t.feed(0.5, at: 0.3))
        XCTAssertEqual(t.inProgressAmplitude, 0, accuracy: 1e-9)
    }

    // MARK: 4. inProgressAmplitude

    func testInProgressAmplitude() {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(5, at: 0.1))
        XCTAssertEqual(t.inProgressAmplitude, 5, accuracy: 1e-9)
    }

    // MARK: 5. Down move

    func testDownMove() throws {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(-3, at: 0.1))
        XCTAssertNil(t.feed(-8, at: 0.2))
        let m = try XCTUnwrap(t.feed(-5, at: 0.3))
        XCTAssertEqual(m.direction, -1)
        XCTAssertEqual(m.startValue, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endValue, -8, accuracy: 1e-9)
        XCTAssertEqual(m.startTime, 0, accuracy: 1e-9)
        XCTAssertEqual(m.endTime, 0.2, accuracy: 1e-9)
        XCTAssertEqual(m.amplitude, 8, accuracy: 1e-9)
        XCTAssertEqual(m.duration, 0.2, accuracy: 1e-9)
    }

    // MARK: 6. Moves chain (a second move follows the first)

    func testMovesChain() throws {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(-3, at: 0.1))
        XCTAssertNil(t.feed(-8, at: 0.2))
        let first = try XCTUnwrap(t.feed(-5, at: 0.3))
        XCTAssertNotNil(first)
        XCTAssertNil(t.feed(-1, at: 0.4))
        let second = try XCTUnwrap(t.feed(-4, at: 0.5))
        XCTAssertEqual(second.direction, 1)
        XCTAssertEqual(second.startValue, -8, accuracy: 1e-9)
        XCTAssertEqual(second.endValue, -1, accuracy: 1e-9)
        XCTAssertEqual(second.startTime, 0.2, accuracy: 1e-9)
        XCTAssertEqual(second.endTime, 0.4, accuracy: 1e-9)
    }

    // MARK: 7. reset forgets the move

    func testResetForgetsTheMove() {
        var t = HeadMoveTracker(noise: 2, settle: 0.2)
        XCTAssertNil(t.feed(0, at: 0))
        XCTAssertNil(t.feed(5, at: 0.1))
        t.reset()
        XCTAssertEqual(t.inProgressAmplitude, 0, accuracy: 1e-9)
        XCTAssertNil(t.feed(5, at: 0.2))
    }

    // MARK: 8. Banner texts

    func testBannerTexts() {
        XCTAssertEqual(HeadGesture.nod.bannerText, "Liked with a nod")
        XCTAssertEqual(HeadGesture.shake.bannerText, "Skipped with a shake")
    }
}
