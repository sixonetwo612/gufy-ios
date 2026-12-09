import XCTest
@testable import GufyPlayer

final class ListeningClockTests: XCTestCase {
    private func emptyGrid() -> [[Int]] { Array(repeating: Array(repeating: 0, count: 24), count: 7) }

    func testTotalsBusiestAndTop() {
        var grid = emptyGrid()
        grid[0][21] = 3
        grid[6][21] = 2
        grid[2][8] = 5
        let totals = ListeningClock.hourTotals(grid)
        XCTAssertEqual(totals.count, 24)
        XCTAssertEqual(totals[21], 5)
        XCTAssertEqual(totals[8], 5)
        XCTAssertEqual(totals.reduce(0, +), 10)
        XCTAssertEqual(ListeningClock.busiestHour(totals), 8)
        XCTAssertEqual(ListeningClock.topHours(totals, count: 3), [8, 21])
    }

    func testAllZero() {
        let totals = ListeningClock.hourTotals(emptyGrid())
        XCTAssertNil(ListeningClock.busiestHour(totals))
        XCTAssertEqual(ListeningClock.topHours(totals, count: 3), [])
    }

    func testEmptyGrid() {
        XCTAssertEqual(ListeningClock.hourTotals([]), Array(repeating: 0, count: 24))
    }

    func testShortRow() {
        let totals = ListeningClock.hourTotals([[1, 2], Array(repeating: 1, count: 24)])
        XCTAssertEqual(totals[0], 2)
        XCTAssertEqual(totals[1], 3)
        XCTAssertEqual(totals[2], 1)
    }
}
