import XCTest
@testable import GufyPlayer

final class WordHighlightTests: XCTestCase {
    private let words = [LyricWord(time: 10, text: "Paper "), LyricWord(time: 12, text: "moons")]
    private var lines: [LyricLine] {
        [LyricLine(time: 10, text: "Paper moons", words: words), LyricLine(time: 15, text: "ab cd")]
    }

    func testWhichWords() {
        XCTAssertNil(WordHighlight.off.words(lines: lines, number: 0))
        XCTAssertEqual(WordHighlight.timed.words(lines: lines, number: 0), words)
        XCTAssertNil(WordHighlight.timed.words(lines: lines, number: 1))
        XCTAssertEqual(WordHighlight.always.words(lines: lines, number: 0), words)
        XCTAssertEqual(WordHighlight.always.words(lines: lines, number: 1),
                       LyricEstimate.estimatedWords(text: "ab cd", start: 15, end: 20))
    }

    func testLineEnd() {
        XCTAssertEqual(WordHighlight.lineEnd(lines, 0), 15)
        XCTAssertEqual(WordHighlight.lineEnd(lines, 1), 20)
    }

    private func check(at seconds: Double, lit: String, dim: String, line: UInt = #line) {
        let parts = WordHighlight.split(words, lineEnd: 15, at: seconds)
        XCTAssertEqual(parts.0, lit, line: line)
        XCTAssertEqual(parts.1, dim, line: line)
    }

    func testSplit() {
        check(at: 9, lit: "", dim: "Paper moons")
        check(at: 11, lit: "Pap", dim: "er moons")          // half of the 6 characters "Paper "
        check(at: 13.5, lit: "Paper mo", dim: "ons")        // half of "moons": 2 letters
        check(at: 20, lit: "Paper moons", dim: "")
    }
}
