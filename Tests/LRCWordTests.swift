import XCTest
@testable import GufyPlayer

// Pins the word-stamp rules in LRC.parse (Batch 6, word-by-word highlight).
final class LRCWordTests: XCTestCase {
    private func w(_ time: Double, _ text: String) -> LyricWord { LyricWord(time: time, text: text) }

    func testWordStampsGiveWords() {
        let line = LRC.parse("[00:10.00]<00:10.00>Hel<00:10.40>lo <00:10.80>world")[0]
        XCTAssertEqual(line.text, "Hello world")
        XCTAssertEqual(line.words, [w(10, "Hel"), w(10.4, "lo "), w(10.8, "world")])
    }

    func testNoWordStampsGivesNilWords() {
        XCTAssertNil(LRC.parse("[00:10.00]Hello world")[0].words)
        XCTAssertNil(LRC.parse("[00:10.00]a < b and c > d")[0].words)
    }

    func testTextBeforeTheFirstWordStampStartsWithTheLine() {
        let line = LRC.parse("[00:05.00]Oh <00:06.00>yeah")[0]
        XCTAssertEqual(line.words, [w(5, "Oh "), w(6, "yeah")])
    }

    func testSpacesOnlyPieceJoinsTheWordBefore() {
        let line = LRC.parse("[00:01.00]<00:01.00>a<00:02.00> <00:03.00>b")[0]
        XCTAssertEqual(line.words, [w(1, "a "), w(3, "b")])
        XCTAssertEqual(line.text, "a b")
    }

    func testEndStampIsDroppedAndEdgesTrimmed() {
        let line = LRC.parse("[00:01.00] <00:01.00>  go <00:02.00>now  <00:03.00>")[0]
        XCTAssertEqual(line.words, [w(1, "go "), w(2, "now")])
        XCTAssertEqual(line.text, "go now")
    }

    func testEarlierWordStampMovesUp() {
        let line = LRC.parse("[00:10.00]<00:09.00>a <00:12.00>b <00:11.00>c")[0]
        XCTAssertEqual(line.words, [w(10, "a "), w(12, "b "), w(12, "c")])
    }

    func testOffsetMovesWordsToo() {
        let line = LRC.parse("[offset:+500]\n[00:10.00]<00:10.00>a <00:11.00>b")[0]
        XCTAssertEqual(line.time, 9.5)
        XCTAssertEqual(line.words, [w(9.5, "a "), w(10.5, "b")])
    }

    func testRepeatedLineStampsShiftTheWords() {
        let lines = LRC.parse("[00:10.00][01:00.00]<00:10.00>la <00:10.50>la")
        XCTAssertEqual(lines.map(\.time), [10, 60])
        XCTAssertEqual(lines[1].words, [w(60, "la "), w(60.5, "la")])
    }

    func testOnlyAStampGivesAnEmptyLineWithNoWords() {
        let line = LRC.parse("[00:10.00]<00:10.00>")[0]
        XCTAssertEqual(line.text, "")
        XCTAssertNil(line.words)
    }

    func testCurrentWordAndProgress() {
        let words = [w(10, "a "), w(12, "b")]
        XCTAssertNil(LRC.currentWord(words, at: 9.9))
        XCTAssertEqual(LRC.currentWord(words, at: 10), 0)
        XCTAssertEqual(LRC.currentWord(words, at: 12.5), 1)
        XCTAssertEqual(LRC.wordProgress(words, index: 0, lineEnd: 15, at: 11), 0.5, accuracy: 1e-9)
        XCTAssertEqual(LRC.wordProgress(words, index: 1, lineEnd: 15, at: 13.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(LRC.wordProgress(words, index: 1, lineEnd: 15, at: 20), 1)
        XCTAssertEqual(LRC.wordProgress(words, index: 0, lineEnd: 15, at: 9), 0)
        XCTAssertEqual(LRC.wordProgress(words, index: 1, lineEnd: 11, at: 12), 1)
        XCTAssertEqual(LRC.wordProgress(words, index: 5, lineEnd: 15, at: 12), 0)
    }

    func testOldCachedLinesWithoutWordsStillDecode() throws {
        let data = Data(#"[{"time":1.5,"text":"Hi"}]"#.utf8)
        let lines = try JSONDecoder().decode([LyricLine].self, from: data)
        XCTAssertEqual(lines, [LyricLine(time: 1.5, text: "Hi")])
    }

    // Property test: random enhanced lines keep the rules that must always hold.
    func testRandomLinesKeepTheRules() {
        var seed: UInt64 = 0x5EED_1234
        func next(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        let bits = ["la", "Hel", "lo", " ", "  ", "é", "<", ">", "x y", "", "\t", "ok "]
        for _ in 0..<2000 {
            let lineTime = Double(next(300))
            var raw = String(format: "[%02d:%05.2f]", Int(lineTime) / 60, lineTime.truncatingRemainder(dividingBy: 60))
            for _ in 0..<next(8) {
                if next(2) == 0 {
                    let t = lineTime + Double(next(80)) / 10 - 1
                    raw += String(format: "<%02d:%05.2f>", Int(max(0, t)) / 60, max(0, t).truncatingRemainder(dividingBy: 60))
                }
                raw += bits[next(bits.count)]
            }
            for line in LRC.parse(raw) {
                guard let words = line.words else { continue }
                XCTAssertFalse(words.isEmpty, raw)
                XCTAssertEqual(words.map(\.text).joined(), line.text, raw)
                XCTAssertTrue(words.allSatisfy { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }, raw)
                XCTAssertGreaterThanOrEqual(words[0].time, line.time ?? 0, raw)
                XCTAssertEqual(words.map(\.time), words.map(\.time).sorted(), raw)
            }
        }
    }
}
