import XCTest
@testable import GufyPlayer

// Batch 9a, L2: pins AltCoverMath. Skipped until L2 builds it.
final class AltCoverMathTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until L2") }

    func testInterval() {
        XCTAssertNil(AltCoverMath.interval(seconds: 0))
        XCTAssertNil(AltCoverMath.interval(seconds: -3))
        XCTAssertEqual(AltCoverMath.interval(seconds: 1), 1)
        XCTAssertEqual(AltCoverMath.interval(seconds: 8), 8)
        XCTAssertEqual(AltCoverMath.interval(seconds: 600), 600)
        XCTAssertEqual(AltCoverMath.interval(seconds: 1000), 600)
    }

    func testNextIndex() {
        XCTAssertEqual(AltCoverMath.nextIndex(after: 0, count: 3), 1)
        XCTAssertEqual(AltCoverMath.nextIndex(after: 1, count: 3), 2)
        XCTAssertEqual(AltCoverMath.nextIndex(after: 2, count: 3), 0)
        XCTAssertEqual(AltCoverMath.nextIndex(after: 5, count: 3), 0)
        XCTAssertEqual(AltCoverMath.nextIndex(after: -1, count: 3), 0)
        XCTAssertEqual(AltCoverMath.nextIndex(after: 0, count: 1), 0)
        XCTAssertEqual(AltCoverMath.nextIndex(after: 0, count: 0), 0)
    }

    func testRoomLeft() {
        XCTAssertEqual(AltCoverMath.roomLeft(count: 0), 10)
        XCTAssertEqual(AltCoverMath.roomLeft(count: 7), 3)
        XCTAssertEqual(AltCoverMath.roomLeft(count: 10), 0)
        XCTAssertEqual(AltCoverMath.roomLeft(count: 12), 0)
    }

    func testCentreSquare() {
        XCTAssertEqual(AltCoverMath.centreSquare(width: 400, height: 300), CGRect(x: 50, y: 0, width: 300, height: 300))
        XCTAssertEqual(AltCoverMath.centreSquare(width: 300, height: 500), CGRect(x: 0, y: 100, width: 300, height: 300))
        XCTAssertEqual(AltCoverMath.centreSquare(width: 200, height: 200), CGRect(x: 0, y: 0, width: 200, height: 200))
        XCTAssertEqual(AltCoverMath.centreSquare(width: 0, height: 10), CGRect(x: 0, y: 5, width: 0, height: 0))
        XCTAssertEqual(AltCoverMath.centreSquare(width: -4, height: 10), CGRect(x: 0, y: 5, width: 0, height: 0))
    }
}
