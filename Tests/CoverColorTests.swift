import XCTest
@testable import GufyPlayer

// The cover colour maths: given pixels, expect a colour.
final class CoverColorTests: XCTestCase {
    private func assertColour(_ c: RGBColor?, _ r: Double, _ g: Double, _ b: Double,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let c = c else { return XCTFail("no colour", file: file, line: line) }
        XCTAssertEqual(c.r, r, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.g, g, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.b, b, accuracy: 0.001, file: file, line: line)
    }

    func testMeanOfTwoPixels() {
        // Pure red and pure blue average to (127.5, 0, 127.5).
        let pixels: [UInt8] = [255, 0, 0, 255, 0, 0, 255, 255]
        assertColour(CoverColorMath.mean(rgba: pixels), 0.5, 0, 0.5)
    }

    func testEmptyPixelsGiveNoColour() {
        XCTAssertNil(CoverColorMath.mean(rgba: []))
    }

    func testGreyStaysGrey() {
        let pixels: [UInt8] = [128, 128, 128, 255, 128, 128, 128, 255]
        let want = 128.0 / 255.0
        assertColour(CoverColorMath.mainColour(rgba: pixels), want, want, want)
    }

    func testSaturationBoostOfMutedRed() {
        // (200, 100, 100): saturation 0.5 becomes 0.75; brightness 200/255 stays.
        let pixels: [UInt8] = [200, 100, 100, 255]
        assertColour(CoverColorMath.mainColour(rgba: pixels), 200.0 / 255.0, 50.0 / 255.0, 50.0 / 255.0)
    }

    func testSaturationNeverAboveOne() {
        let pixels: [UInt8] = [255, 0, 0, 255]
        assertColour(CoverColorMath.mainColour(rgba: pixels), 1, 0, 0)
    }

    func testTowardWhite() {
        let c = CoverColorMath.towardWhite(RGBColor(r: 0.2, g: 0.4, b: 0.6), amount: 0.15)
        assertColour(c, 0.32, 0.49, 0.66)
    }

    func testHSVRoundTrip() {
        let c = RGBColor(r: 0.3, g: 0.7, b: 0.5)
        let hsv = CoverColorMath.toHSV(c)
        assertColour(CoverColorMath.fromHSV(h: hsv.h, s: hsv.s, v: hsv.v), 0.3, 0.7, 0.5)
    }

    func testTableRoundTrip() {
        var table = CoverColorTable()
        table.colours["/library/metadata/1/thumb/2"] = RGBColor(r: 0.1, g: 0.2, b: 0.3)
        let data = table.encoded()
        XCTAssertNotNil(data)
        XCTAssertEqual(CoverColorTable.decode(data ?? Data()), table)
        XCTAssertNil(CoverColorTable.decode(Data("nonsense".utf8)))
    }
}
