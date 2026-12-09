import XCTest
@testable import GufyPlayer

// Batch 8: tests for MixPointMath (filled by the local worker from the examples in its doc comments).
final class MixPointMathTests: XCTestCase {
    func testHalfway() throws {
        XCTAssertEqual(try XCTUnwrap(MixPointMath.fraction(mixAt: 90, duration: 180)), 0.5, accuracy: 0.001)
    }

    func testClampedToOne() throws {
        XCTAssertEqual(try XCTUnwrap(MixPointMath.fraction(mixAt: 200, duration: 180)), 1, accuracy: 0.001)
    }

    func testClampedToZero() throws {
        XCTAssertEqual(try XCTUnwrap(MixPointMath.fraction(mixAt: -5, duration: 180)), 0, accuracy: 0.001)
    }

    func testNilMixAt() {
        XCTAssertNil(MixPointMath.fraction(mixAt: nil, duration: 180))
    }

    func testZeroDuration() {
        XCTAssertNil(MixPointMath.fraction(mixAt: 90, duration: 0))
    }
}
