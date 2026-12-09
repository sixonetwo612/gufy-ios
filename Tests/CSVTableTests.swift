import XCTest
@testable import GufyPlayer

// Batch 9a: the CSV reader the trackers use (written in the contract commit, so these run from the start).
final class CSVTableTests: XCTestCase {
    func testPlainRows() {
        XCTAssertEqual(CSVTable.parse("a,b,c\n1,2,3\n"), [["a", "b", "c"], ["1", "2", "3"]])
    }

    func testNoFinalLineBreak() {
        XCTAssertEqual(CSVTable.parse("a"), [["a"]])
    }

    func testEmptyText() {
        XCTAssertEqual(CSVTable.parse(""), [])
    }

    func testQuotedComma() {
        XCTAssertEqual(CSVTable.parse("\"x, y\",z"), [["x, y", "z"]])
    }

    func testDoubledQuotes() {
        XCTAssertEqual(CSVTable.parse("\"say \"\"hi\"\"\",2"), [["say \"hi\"", "2"]])
    }

    func testLineBreakInsideQuotesAndCRLFRows() {
        XCTAssertEqual(CSVTable.parse("\"line1\nline2\",b\r\nc,d\r\n"), [["line1\nline2", "b"], ["c", "d"]])
    }

    func testLoneCarriageReturnEndsRow() {
        XCTAssertEqual(CSVTable.parse("a\rb"), [["a"], ["b"]])
    }

    func testRaggedRows() {
        XCTAssertEqual(CSVTable.parse("a,b\nc\n"), [["a", "b"], ["c"]])
    }

    func testEmptyCells() {
        XCTAssertEqual(CSVTable.parse(",,\n"), [["", "", ""]])
    }

    func testEmptyQuotedCell() {
        XCTAssertEqual(CSVTable.parse("\"\",x"), [["", "x"]])
    }

    func testBlankLinesSkipped() {
        XCTAssertEqual(CSVTable.parse("a\n\nb\n"), [["a"], ["b"]])
    }

    func testByteOrderMarkDropped() {
        XCTAssertEqual(CSVTable.parse("\u{FEFF}a,b"), [["a", "b"]])
    }

    func testQuoteInsideUnquotedCellIsText() {
        XCTAssertEqual(CSVTable.parse("ab\"c,d"), [["ab\"c", "d"]])
    }

    func testTextAfterClosingQuoteKept() {
        XCTAssertEqual(CSVTable.parse("\"ab\"c,d"), [["abc", "d"]])
    }

    func testUnclosedQuoteRunsToEnd() {
        XCTAssertEqual(CSVTable.parse("\"ab,c\nd"), [["ab,c\nd"]])
    }

    func testUnicode() {
        XCTAssertEqual(CSVTable.parse("é,🔥,℗ 2017\n"), [["é", "🔥", "℗ 2017"]])
    }

    func testSheetShapedRow() {
        // As the real tracker export writes a header with a two-line cell and a song row.
        let text = "Era,Name,\"Notes\n(Join!)\",Link(s)\n530,\"Grind\n(prod. X)\",,https://pillows.su/f/abc\n"
        XCTAssertEqual(CSVTable.parse(text), [
            ["Era", "Name", "Notes\n(Join!)", "Link(s)"],
            ["530", "Grind\n(prod. X)", "", "https://pillows.su/f/abc"],
        ])
    }
}
