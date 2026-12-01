import XCTest
@testable import GufyPlayer

final class LRCTests: XCTestCase {
    private func times(_ lines: [LyricLine]) -> [Double] { lines.map { $0.time ?? -1 } }
    private func texts(_ lines: [LyricLine]) -> [String] { lines.map(\.text) }

    func testTwoDigitFraction() {
        let lines = LRC.parse("[01:02.50]Hello")
        XCTAssertEqual(times(lines), [62.5])
        XCTAssertEqual(texts(lines), ["Hello"])
    }

    func testThreeDigitFraction() {
        XCTAssertEqual(times(LRC.parse("[00:10.250]x")), [10.25])
        XCTAssertEqual(times(LRC.parse("[02:00.005]x")), [120.005])
    }

    func testNoFraction() {
        XCTAssertEqual(times(LRC.parse("[00:07]x")), [7])
    }

    func testSeveralStampsOnOneLineMakeSeveralLinesInTimeOrder() {
        let lines = LRC.parse("[00:30.00][00:10.00]La la\n[00:20.00]Middle")
        XCTAssertEqual(times(lines), [10, 20, 30])
        XCTAssertEqual(texts(lines), ["La la", "Middle", "La la"])
    }

    func testPositiveOffsetShowsLinesEarlier() {
        let lines = LRC.parse("[offset:+500]\n[00:10.00]A")
        XCTAssertEqual(times(lines), [9.5])
    }

    func testNegativeOffsetShowsLinesLater() {
        let lines = LRC.parse("[offset:-500]\n[00:10.00]A")
        XCTAssertEqual(times(lines), [10.5])
    }

    func testOffsetNeverGoesBelowZero() {
        XCTAssertEqual(times(LRC.parse("[offset:2000]\n[00:01.00]A")), [0])
    }

    func testBlankStampedLineIsKeptAsEmptyText() {
        let lines = LRC.parse("[00:10.00]A\n[00:14.00]\n[00:18.00]B")
        XCTAssertEqual(texts(lines), ["A", "", "B"])
        XCTAssertEqual(times(lines), [10, 14, 18])
    }

    func testBlankFileLinesAndMetadataAreSkipped() {
        let text = "[ar:Someone]\n[ti:Title]\n[al:Album]\n[by:me]\n[length:03:10]\n\n[00:05.00]Only line\n"
        let lines = LRC.parse(text)
        XCTAssertEqual(texts(lines), ["Only line"])
        XCTAssertEqual(times(lines), [5])
    }

    func testWordStampsAreRemoved() {
        let lines = LRC.parse("[00:10.00]<00:10.00>Hel<00:10.40>lo <00:10.80>world")
        XCTAssertEqual(texts(lines), ["Hello world"])
    }

    func testPlainTextWithoutStampsGivesNoTimedLines() {
        XCTAssertTrue(LRC.parse("Just some words\nand more").isEmpty)
    }

    func testWindowsLineEndings() {
        let lines = LRC.parse("[00:01.00]A\r\n[00:02.00]B\r\n")
        XCTAssertEqual(texts(lines), ["A", "B"])
    }

    func testPlainLyricsKeepOneBlankBetweenVerses() {
        let lines = LRC.plain("One\nTwo\n\n\n\nThree\n\n")
        XCTAssertEqual(texts(lines), ["One", "Two", "", "Three"])
        XCTAssertTrue(lines.allSatisfy { $0.time == nil })
    }

    // MARK: current line

    func testCurrentIndexBeforeTheFirstLineIsNil() {
        XCTAssertNil(LRC.currentIndex(times: [5, 10, 15], at: 4.9))
        XCTAssertNil(LRC.currentIndex(times: [], at: 3))
    }

    func testCurrentIndexPicksTheLastLineStartedAlready() {
        let t: [Double] = [5, 10, 15]
        XCTAssertEqual(LRC.currentIndex(times: t, at: 5), 0)
        XCTAssertEqual(LRC.currentIndex(times: t, at: 9.99), 0)
        XCTAssertEqual(LRC.currentIndex(times: t, at: 10), 1)
        XCTAssertEqual(LRC.currentIndex(times: t, at: 14), 1)
        XCTAssertEqual(LRC.currentIndex(times: t, at: 15), 2)
        XCTAssertEqual(LRC.currentIndex(times: t, at: 999), 2)
    }

    func testCurrentIndexWithEqualTimesTakesTheLast() {
        XCTAssertEqual(LRC.currentIndex(times: [5, 5, 9], at: 6), 1)
    }
}
