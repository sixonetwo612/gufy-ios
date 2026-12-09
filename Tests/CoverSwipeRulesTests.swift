import XCTest
@testable import GufyPlayer

final class CoverSwipeRulesTests: XCTestCase {
    private func decide(_ dx: CGFloat, _ dy: CGFloat, predicted: CGFloat? = nil,
                        pinching: Bool = false, menu: Bool = false) -> CoverSwipe {
        CoverSwipeRules.decide(dx: dx, dy: dy, predictedDx: predicted ?? dx, pinching: pinching, menuOpen: menu)
    }

    func testRightIsPrevious() { XCTAssertEqual(decide(80, 10), .previous) }
    func testLeftIsNext() { XCTAssertEqual(decide(-80, 10), .next) }
    func testTooDiagonalIsNothing() { XCTAssertEqual(decide(80, 50), .none) }
    func testTooShortIsNothing() { XCTAssertEqual(decide(50, 0), .none) }
    func testQuickFlickSkips() { XCTAssertEqual(decide(-40, 5, predicted: -130), .next) }
    func testPinchingIsNothing() { XCTAssertEqual(decide(80, 10, pinching: true), .none) }
    func testOpenMenuIsNothing() { XCTAssertEqual(decide(80, 10, menu: true), .none) }
    func testFollowIsDampedAndSigned() {
        XCTAssertEqual(CoverSwipeRules.follow(dx: 0), 0)
        XCTAssertLessThan(CoverSwipeRules.follow(dx: -50), 0)
        XCTAssertLessThanOrEqual(CoverSwipeRules.follow(dx: 5000), 40)
    }
}
