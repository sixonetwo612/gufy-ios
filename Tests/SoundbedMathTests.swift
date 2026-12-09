import XCTest
@testable import GufyPlayer

// Batch 9b, L2: pins the soundbed's volume envelope. Skipped until L2 builds it.
final class SoundbedMathTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until L2") }

    func testGain() {
        let cases: [(Double, Float)] = [(-1, 0), (0, 0), (5, 0.15625), (10, 0.5), (20, 1), (300, 1), (620, 1),
                                        (627.5, 0.84375), (635, 0.5), (650, 0), (700, 0)]
        for (t, want) in cases {
            XCTAssertEqual(SoundbedMath.gain(at: t, holdSeconds: 600), want, accuracy: 0.00001, "t = \(t)")
        }
        XCTAssertEqual(SoundbedMath.gain(at: 35, holdSeconds: 0), 0.5, accuracy: 0.00001)
    }

    func testTotalSeconds() {
        XCTAssertEqual(SoundbedMath.totalSeconds(holdSeconds: 600), 650)
        XCTAssertEqual(SoundbedMath.totalSeconds(holdSeconds: 0), 50)
    }
}
