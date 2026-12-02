import XCTest
@testable import GufyPlayer

// The Milk visualizer's colour loop: the desktop's viz_palette.rs tests, plus exact answers worked out by
// running the desktop's Rust code itself on the same input (a byte may differ by one from rounding).
final class MilkPaletteTests: XCTestCase {
    private typealias RGB = SIMD3<UInt8>

    // A picture of flat patches, `count` pixels each.
    private func cover(_ parts: [(RGB, Int)]) -> [RGB] {
        parts.flatMap { [RGB](repeating: $0.0, count: $0.1) }
    }

    private func assertClose(_ got: RGB, _ want: [Int], _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let gotValues = [Int(got.x), Int(got.y), Int(got.z)]
        for i in 0..<3 {
            XCTAssertLessThanOrEqual(abs(gotValues[i] - want[i]), 1, "\(message) got \(gotValues) want \(want)", file: file, line: line)
        }
    }

    private func loopPixel(_ bytes: [UInt8], _ step: Int) -> [Int] {
        [Int(bytes[step * 4]), Int(bytes[step * 4 + 1]), Int(bytes[step * 4 + 2]), Int(bytes[step * 4 + 3])]
    }

    func testConstants() {
        XCTAssertEqual(MilkPalette.loopSteps, 256)
        XCTAssertEqual(MilkPalette.most, 12)
        XCTAssertEqual(MilkPalette.fewest, 3)
    }

    func testNoPictureGivesNoColours() {
        XCTAssertTrue(MilkPalette.mainColours([], most: 9).isEmpty)
    }

    func testEmptyLoopIsAllWhite() {
        let bytes = MilkPalette.loop([])
        XCTAssertEqual(bytes.count, 256 * 4)
        XCTAssertTrue(bytes.allSatisfy { $0 == 255 })
    }

    func testOneColourLoopIsThatColourEverywhere() {
        // The Rust answer for [200, 30, 30] on its own.
        let bytes = MilkPalette.loop([RGB(200, 30, 30)])
        XCTAssertEqual(bytes.count, 256 * 4)
        for step in [0, 100, 125, 255] {
            let pixel = loopPixel(bytes, step)
            for (got, want) in zip(pixel, [255, 108, 95, 255]) { XCTAssertLessThanOrEqual(abs(got - want), 1, "step \(step)") }
        }
    }

    func testLoopOfThreeColoursMatchesTheDesktop() {
        let bytes = MilkPalette.loop([RGB(255, 0, 0), RGB(0, 255, 0), RGB(0, 0, 255)])
        XCTAssertEqual(bytes.count, 256 * 4)
        let expected: [(Int, [Int])] = [(0, [255, 97, 77, 255]), (64, [156, 255, 61, 255]), (128, [0, 219, 240, 255]), (255, [255, 97, 77, 255])]
        for (step, want) in expected {
            let got = loopPixel(bytes, step)
            for i in 0..<4 { XCTAssertLessThanOrEqual(abs(got[i] - want[i]), 1, "step \(step) channel \(i): \(got)") }
        }
    }

    func testTheLoopComesBackRoundToWhereItStarted() {
        let bytes = MilkPalette.loop([RGB(255, 0, 0), RGB(0, 255, 0), RGB(0, 0, 255)])
        for step in 0..<MilkPalette.loopSteps {
            let here = loopPixel(bytes, step)
            let next = loopPixel(bytes, (step + 1) % MilkPalette.loopSteps)
            let jump = (0..<3).map { abs(here[$0] - next[$0]) }.max() ?? 0
            XCTAssertLessThan(jump, 40, "a jump of \(jump) at step \(step)")
        }
    }

    func testTwoColourPictureGivesBothColoursAndAThird() {
        let pixels = cover([(RGB(200, 30, 30), 100), (RGB(30, 60, 200), 60)])
        let found = MilkPalette.mainColours(pixels, most: 9)
        // Rust: [[200, 30, 30], [30, 60, 200], [255, 93, 81]] (the third is made so the loop has room to move).
        XCTAssertEqual(found.count, 3)
        assertClose(found[0], [200, 30, 30], "commonest first")
        assertClose(found[1], [30, 60, 200], "second")
        assertClose(found[2], [255, 93, 81], "made-up lighter third")
    }

    func testPlainCoverGetsThreeOfItsOwnColour() {
        let found = MilkPalette.mainColours(cover([(RGB(40, 40, 44), 100)]), most: 9)
        // Rust: [[40, 40, 44], [82, 82, 86], [104, 104, 109]].
        XCTAssertEqual(found.count, 3)
        assertClose(found[0], [40, 40, 44])
        assertClose(found[1], [82, 82, 86])
        assertClose(found[2], [104, 104, 109])
    }

    func testCoverWithFourColoursGivesFour() {
        let pixels = cover([(RGB(220, 30, 30), 900), (RGB(30, 60, 220), 700), (RGB(240, 220, 40), 400), (RGB(20, 20, 24), 300)])
        XCTAssertEqual(MilkPalette.mainColours(pixels, most: 9).count, 4)
    }

    func testBusyCoverStopsAtTheLimitAndCanGoUpToTwelve() {
        var parts: [(RGB, Int)] = []
        for index in 0..<16 {
            parts.append((RGB(UInt8(index * 16), UInt8(255 - index * 15), UInt8((index * 37) % 255)), 150))
        }
        let pixels = cover(parts)
        XCTAssertEqual(MilkPalette.mainColours(pixels, most: 9).count, 9)
        XCTAssertEqual(MilkPalette.mainColours(pixels, most: 12).count, 12)
        XCTAssertEqual(MilkPalette.mainColours(pixels, most: 99).count, 12)
        XCTAssertEqual(MilkPalette.mainColours(pixels, most: 3).count, 3)
    }

    func testTwoShadesOfOneColourAreOneColour() {
        let found = MilkPalette.mainColours(cover([(RGB(200, 30, 30), 1000), (RGB(205, 32, 28), 1000), (RGB(20, 40, 200), 1000)]), most: 9)
        let reds = found.filter { $0.x > 150 && $0.z < 80 }.count
        XCTAssertEqual(reds, 1, "\(found)")
    }

    func testSmallVividLogoCountsButSmallDullPatchDoesNot() {
        let vivid = cover([(RGB(30, 30, 34), 2200), (RGB(235, 225, 215), 1200), (RGB(255, 0, 90), 20)])
        XCTAssertEqual(MilkPalette.mainColours(vivid, most: 9).count, 3)
        let dull = cover([(RGB(30, 30, 34), 2200), (RGB(235, 225, 215), 1200), (RGB(120, 120, 118), 20), (RGB(200, 80, 60), 500)])
        let found = MilkPalette.mainColours(dull, most: 9)
        XCTAssertFalse(found.contains { c in [c.x, c.y, c.z].allSatisfy { $0 >= 100 && $0 < 140 } }, "\(found)")
    }

    func testColoursSurviveTheTripToLabAndBack() {
        let samples: [[Int]] = [[255, 0, 0], [12, 200, 90], [0, 0, 0], [255, 255, 255], [128, 64, 200]]
        for colour in samples {
            let rgb = SIMD3<Float>(Float(colour[0]) / 255, Float(colour[1]) / 255, Float(colour[2]) / 255)
            let back = MilkPalette.rgbOf(MilkPalette.labOf(rgb))
            let backBytes = [back.x, back.y, back.z].map { Int(($0 * 255).rounded()) }
            for i in 0..<3 { XCTAssertLessThanOrEqual(abs(backBytes[i] - colour[i]), 2, "\(colour) came back \(backBytes)") }
        }
    }

    func testTuningDoesWhatItSays() {
        let colours = [RGB(200, 40, 40), RGB(40, 180, 60), RGB(40, 60, 200)]
        let plain = MilkPalette.loop(colours)
        var greyTuning = MilkPalette.Tuning()
        greyTuning.saturation = 0
        let grey = MilkPalette.loop(colours, tuning: greyTuning)
        func spread(_ bytes: [UInt8], _ step: Int) -> Int {
            let part = [Int(bytes[step * 4]), Int(bytes[step * 4 + 1]), Int(bytes[step * 4 + 2])]
            return (part.max() ?? 0) - (part.min() ?? 0)
        }
        XCTAssertLessThanOrEqual(spread(grey, 0), 3)
        XCTAssertGreaterThan(spread(plain, 0), 40)
        var dimTuning = MilkPalette.Tuning()
        dimTuning.brightness = 0.5
        let dim = MilkPalette.loop(colours, tuning: dimTuning)
        func total(_ bytes: [UInt8]) -> Int { stride(from: 0, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) + Int(bytes[$1 + 1]) + Int(bytes[$1 + 2]) } }
        XCTAssertLessThan(total(dim), total(plain))
    }

    func testGreyTuningMatchesTheDesktopValue() {
        // Rust: loop of [[200, 40, 40], [40, 180, 60]] with saturation 0 starts at 172, 172, 172.
        var tuning = MilkPalette.Tuning()
        tuning.saturation = 0
        let bytes = MilkPalette.loop([RGB(200, 40, 40), RGB(40, 180, 60)], tuning: tuning)
        let pixel = loopPixel(bytes, 0)
        for i in 0..<3 { XCTAssertLessThanOrEqual(abs(pixel[i] - 172), 1, "\(pixel)") }
        XCTAssertEqual(pixel[3], 255)
    }

    func testADarkCoverIsStillSeen() {
        let bytes = MilkPalette.loop([RGB(10, 8, 30), RGB(30, 8, 12), RGB(8, 30, 12)])
        var brightest = 0
        for step in 0..<MilkPalette.loopSteps {
            let pixel = loopPixel(bytes, step)
            brightest = max(brightest, pixel[0], pixel[1], pixel[2])
        }
        XCTAssertGreaterThan(brightest, 90)
    }
}
