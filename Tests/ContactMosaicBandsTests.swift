import XCTest
@testable import GufyPlayer

// The Contact sheet's bands, and the faster frame search against the old one.
final class ContactMosaicBandsTests: XCTestCase {
    // 400 eras: every fourth is a double frame, and so is the playing one.
    private func spans(playing: Int?) -> [Int] {
        (0..<400).map { $0 % 4 == 0 || $0 == playing ? 2 : 1 }
    }

    private let cases: [Int?] = [nil, 0, 5, 37, 399]

    func testBandsCoverEveryFrameOnce() {
        for playing in cases {
            let mosaic = ContactMosaic(spans: spans(playing: playing))
            XCTAssertEqual(mosaic.bands.flatMap { $0.items }.sorted(), Array(0..<400), "\(String(describing: playing))")
            var nextRow = 0
            for band in mosaic.bands {
                XCTAssertEqual(band.firstRow, nextRow)
                XCTAssertLessThanOrEqual(band.rowCount, 4)
                nextRow += band.rowCount
                XCTAssertEqual(band.items, band.items.sorted())
                for i in band.items {
                    let cell = mosaic.cells[i]
                    XCTAssertGreaterThanOrEqual(cell.row, band.firstRow)
                    XCTAssertLessThanOrEqual(cell.row + cell.span, band.firstRow + band.rowCount)
                }
            }
            XCTAssertEqual(nextRow, mosaic.rows)
        }
    }

    func testEmptySheetHasNoBands() {
        XCTAssertTrue(ContactMosaic(spans: []).bands.isEmpty)
    }

    func testFramesAreWhereTheOldSearchPutThem() {
        for playing in cases {
            let spans = spans(playing: playing)
            let old = oldLayout(spans: spans)
            let mosaic = ContactMosaic(spans: spans)
            XCTAssertEqual(mosaic.cells, old.cells, "\(String(describing: playing))")
            XCTAssertEqual(mosaic.rows, old.rows)
        }
    }

    // The search as it was: from row 0 for every frame.
    private func oldLayout(spans: [Int]) -> (cells: [ContactMosaic.Cell], rows: Int) {
        var taken: [[Bool]] = []
        var out: [ContactMosaic.Cell] = []
        func free(_ c: Int, _ r: Int, _ s: Int) -> Bool {
            for rr in r..<(r + s) {
                for cc in c..<(c + s) where rr < taken.count && taken[rr][cc] { return false }
            }
            return true
        }
        for span in spans {
            var r = 0
            var placed = false
            while !placed {
                while taken.count < r + span { taken.append([false, false, false, false]) }
                for c in 0...(4 - span) where free(c, r, span) {
                    for rr in r..<(r + span) { for cc in c..<(c + span) { taken[rr][cc] = true } }
                    out.append(ContactMosaic.Cell(column: c, row: r, span: span))
                    placed = true
                    break
                }
                r += 1
            }
        }
        return (out, taken.count)
    }
}
