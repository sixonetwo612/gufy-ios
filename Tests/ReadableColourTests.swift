import XCTest
@testable import GufyPlayer

// Accents stay readable whatever the art's colour is, and dark logos are recognised.
final class ReadableColourTests: XCTestCase {
    private let fallback = RGBColor(r: 0.66, g: 0.81, b: 0.91)
    private let ground = RGBColor(r: 0.09, g: 0.10, b: 0.11)

    private func accent(_ r: Double, _ g: Double, _ b: Double) -> RGBColor {
        CoverColorMath.readableAccent(RGBColor(r: r, g: g, b: b), fallback: fallback)
    }

    func testContrastEnds() {
        let black = RGBColor(r: 0, g: 0, b: 0), white = RGBColor(r: 1, g: 1, b: 1)
        XCTAssertEqual(CoverColorMath.contrast(black, white), 21, accuracy: 0.001)
        XCTAssertEqual(CoverColorMath.contrast(white, white), 1, accuracy: 0.001)
    }

    func testNoHueGivesTheFallback() {
        XCTAssertEqual(CoverColorMath.readableAccent(nil, fallback: fallback), fallback)
        XCTAssertEqual(accent(0.4, 0.4, 0.4), fallback)
        XCTAssertEqual(accent(0, 0, 0), fallback)
        XCTAssertEqual(accent(1, 1, 1), fallback)
        XCTAssertEqual(accent(0.03, 0, 0), fallback)
    }

    func testDullOliveTurnsClearAndBright() {
        // Hue 60 degrees, saturation 0.286 lifted to 0.35, full brightness.
        let c = accent(0.35, 0.35, 0.25)
        XCTAssertEqual(c.r, 1, accuracy: 0.001)
        XCTAssertEqual(c.g, 1, accuracy: 0.001)
        XCTAssertEqual(c.b, 0.65, accuracy: 0.001)
    }

    func testDarkBlueStaysBlueButReadable() {
        let c = accent(0.02, 0.04, 0.3)
        XCTAssertGreaterThan(c.b, c.r + 0.1)
        XCTAssertGreaterThanOrEqual(CoverColorMath.contrast(c, ground), 7)
    }

    func testEveryColourIsReadableAndKeepsItsHue() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.1)
        for r in steps { for g in steps { for b in steps {
            let tint = RGBColor(r: r, g: g, b: b)
            let c = accent(r, g, b)
            XCTAssertGreaterThanOrEqual(CoverColorMath.contrast(c, ground), 7, "\(tint)")
            for v in [c.r, c.g, c.b] { XCTAssertTrue((0...1).contains(v), "\(tint) gave \(c)") }
            guard c != fallback else { continue }
            let turn = abs(CoverColorMath.toHSV(c).h - CoverColorMath.toHSV(tint).h)
            XCTAssertLessThan(min(turn, 1 - turn), 0.001, "\(tint) changed hue")
        } } }
    }

    func testLogoInkCountsOnlyWhatIsDrawn() throws {
        // A clear pixel, then a white one: only the white one counts.
        XCTAssertEqual(try XCTUnwrap(LogoInk.luminance(premultiplied: [0, 0, 0, 0, 255, 255, 255, 255])), 1, accuracy: 0.001)
        // Half-clear white is stored as 128, 128, 128, 128: still white ink.
        XCTAssertEqual(try XCTUnwrap(LogoInk.luminance(premultiplied: [128, 128, 128, 128])), 1, accuracy: 0.001)
        XCTAssertNil(LogoInk.luminance(premultiplied: [0, 0, 0, 0]))
        XCTAssertNil(LogoInk.luminance(premultiplied: []))
    }

    func testDarkAndLightLogos() {
        let chrome: [UInt8] = [0x2B, 0x2E, 0x36, 255, 0x07, 0x08, 0x0A, 255, 0x6C, 0x72, 0x80, 255]
        XCTAssertTrue(LogoInk.needsEdge(premultiplied: chrome))
        XCTAssertFalse(LogoInk.needsEdge(premultiplied: [255, 80, 160, 255]))
        // White letters with a thin black outline are light enough.
        XCTAssertFalse(LogoInk.needsEdge(premultiplied: [255, 255, 255, 255, 255, 255, 255, 255, 0, 0, 0, 255]))
        XCTAssertFalse(LogoInk.needsEdge(premultiplied: [0, 0, 0, 0]))
    }
}
