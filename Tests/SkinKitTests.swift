import XCTest
@testable import GufyPlayer

// The round song-shape bar turns a touch point into a fraction of the song.
final class SkinKitTests: XCTestCase {
    func testCompassPoints() {
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: -1), 0, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 1, dy: 0), 0.25, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: -1, dy: 0), 0.75, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: 0), 0, accuracy: 1e-9)
    }

    func testAlwaysBelowOne() {
        // Just left of 12 o'clock is nearly a full turn, never 1.
        let f = SkinRing.fraction(dx: -1e-12, dy: -1)
        XCTAssertGreaterThan(f, 0.99)
        XCTAssertLessThan(f, 1)
    }
}
