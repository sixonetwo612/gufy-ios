import XCTest
@testable import GufyPlayer

final class MiniSwipeTests: XCTestCase {
    func testLongLeftSwipeIsNext() {
        XCTAssertEqual(MiniSwipe.action(dx: -60, dy: 5, predictedDx: -70), .next)
    }

    func testLongRightSwipeIsPrevious() {
        XCTAssertEqual(MiniSwipe.action(dx: 60, dy: 5, predictedDx: 70), .previous)
    }

    func testShortFastFlickCounts() {
        XCTAssertEqual(MiniSwipe.action(dx: -25, dy: 3, predictedDx: -150), .next)
    }

    func testShortSlowDragDoesNothing() {
        XCTAssertEqual(MiniSwipe.action(dx: -25, dy: 3, predictedDx: -60), .none)
    }

    func testTooMuchUpDownDoesNothing() {
        XCTAssertEqual(MiniSwipe.action(dx: -60, dy: 50, predictedDx: -70), .none)
    }

    func testFlickTheOtherWayDoesNothing() {
        XCTAssertEqual(MiniSwipe.action(dx: -25, dy: 3, predictedDx: 150), .none)
    }

    func testNoMovementDoesNothing() {
        XCTAssertEqual(MiniSwipe.action(dx: 0, dy: 0, predictedDx: 0), .none)
    }
}
