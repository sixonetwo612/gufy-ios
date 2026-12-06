import XCTest
@testable import GufyPlayer

final class LyricEstimateTests: XCTestCase {
    func testTwoWords() {
        let words = LyricEstimate.estimatedWords(text: "ab cd", start: 10, end: 20)
        XCTAssertEqual(words, [LyricWord(time: 10, text: "ab "), LyricWord(time: 14.25, text: "cd")])
    }

    func testEmptyTextGivesNoWords() {
        XCTAssertEqual(LyricEstimate.estimatedWords(text: "", start: 0, end: 5), [])
    }

    func testNoTimeLeftStartsAtTheLineTime() {
        XCTAssertEqual(LyricEstimate.estimatedWords(text: "solo", start: 3, end: 3), [LyricWord(time: 3, text: "solo")])
    }

    func testJoinedTextIsTheOriginal() {
        for text in ["  leading and  double  spaces ", "one", "a b c d e f", "trailing   "] {
            let words = LyricEstimate.estimatedWords(text: text, start: 1, end: 9)
            XCTAssertEqual(words.map(\.text).joined(), text)
        }
    }
}
