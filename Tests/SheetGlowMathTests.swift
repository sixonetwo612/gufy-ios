import XCTest
@testable import GufyPlayer

final class SheetGlowMathTests: XCTestCase {
    func testSeedIsFixed() {
        XCTAssertEqual(SheetGlowMath.seed(for: ""), 14_695_981_039_346_656_037)
        XCTAssertEqual(SheetGlowMath.seed(for: "a"), 0xaf63dc4c8601ec8c)
    }

    func testSeedZeroColours() {
        let colours = SheetGlowMath.colours(seed: 0)
        XCTAssertEqual(colours.count, 3)
        let want: [(Double, Double, Double)] = [(0.95, 0.2375, 0.2375), (0.95, 0.653125, 0.2375), (0.83125, 0.95, 0.2375)]
        for (got, expected) in zip(colours, want) {
            XCTAssertEqual(got.r, expected.0, accuracy: 0.0001)
            XCTAssertEqual(got.g, expected.1, accuracy: 0.0001)
            XCTAssertEqual(got.b, expected.2, accuracy: 0.0001)
        }
        XCTAssertEqual(SheetGlowMath.colours(seed: 360), colours)   // the seed turns the hue round
    }

    func testSameIDSameColoursDifferentIDsUsuallyDiffer() {
        let ids = ["1AbC", "2xYz", "sheet-three", "d", "e", "f"]
        XCTAssertEqual(SheetGlowMath.colours(seed: SheetGlowMath.seed(for: "1AbC")),
                       SheetGlowMath.colours(seed: SheetGlowMath.seed(for: "1AbC")))
        let distinct = Set(ids.map { SheetGlowMath.colours(seed: SheetGlowMath.seed(for: $0))[0].r })
        XCTAssertGreaterThan(distinct.count, 3)
    }

    func testTiming() {
        XCTAssertEqual(SheetGlowMath.phase(frame: 0, count: 12), 0)
        XCTAssertEqual(SheetGlowMath.phase(frame: 3, count: 12), 0.25)
        XCTAssertEqual(SheetGlowMath.phase(frame: 12, count: 12), 0)
        XCTAssertEqual(SheetGlowMath.phase(frame: 1, count: 0), 0)
        XCTAssertEqual(SheetGlowMath.nextFrame(after: 11, count: 12), 0)
        XCTAssertEqual(SheetGlowMath.nextFrame(after: 2, count: 12), 3)
        XCTAssertEqual(SheetGlowMath.nextFrame(after: 2, count: 0), 0)
        XCTAssertGreaterThan(SheetGlowMath.frameDelay, 0)
    }
}
