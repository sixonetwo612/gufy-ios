import XCTest
@testable import GufyPlayer

final class OnThisDayTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testSameDayEarlierYearMatches() {
        let today = date(2026, 12, 9, 10)
        XCTAssertTrue(OnThisDay.matches(date(2025, 12, 9, 23, 30), today: today, calendar: cal))
        XCTAssertEqual(OnThisDay.yearsAgo(date(2025, 12, 9, 23, 30), today: today, calendar: cal), 1)
    }

    func testNextDayDoesNotMatch() {
        let today = date(2026, 12, 9, 10)
        XCTAssertFalse(OnThisDay.matches(date(2025, 12, 10, 0, 30), today: today, calendar: cal))
    }

    func testSameYearDoesNotMatch() {
        let today = date(2026, 12, 9, 10)
        XCTAssertFalse(OnThisDay.matches(date(2026, 12, 9, 8), today: today, calendar: cal))
    }

    func testLeapDayShowsOnFeb28InNonLeapYear() {
        let today = date(2027, 2, 28, 10)
        XCTAssertTrue(OnThisDay.matches(date(2024, 2, 29), today: today, calendar: cal))
        XCTAssertEqual(OnThisDay.yearsAgo(date(2024, 2, 29), today: today, calendar: cal), 3)
    }

    func testLeapDayOnLeapYear() {
        let today = date(2028, 2, 29, 10)
        XCTAssertTrue(OnThisDay.matches(date(2024, 2, 29), today: today, calendar: cal))
        XCTAssertEqual(OnThisDay.yearsAgo(date(2024, 2, 29), today: today, calendar: cal), 4)
        XCTAssertFalse(OnThisDay.matches(date(2027, 2, 28), today: today, calendar: cal))
    }

    func testPickKeepsLatestPlayPerSongAndOrders() {
        let today = date(2026, 12, 9, 10)
        let plays: [(key: String, at: Date)] = [
            (key: "b", at: date(2025, 12, 9)),
            (key: "a", at: date(2023, 12, 9)),
            (key: "a", at: date(2024, 12, 9)),   // a's most recent: 2 years ago
            (key: "c", at: date(2024, 12, 9)),
            (key: "d", at: date(2026, 12, 9, 8)), // same year: out
            (key: "e", at: date(2025, 11, 9)),    // other day: out
        ]
        let out = OnThisDay.pick(plays: plays, today: today, calendar: cal)
        XCTAssertEqual(out.map { $0.key }, ["b", "a", "c"])
        XCTAssertEqual(out.map { $0.yearsAgo }, [1, 2, 2])
    }

    func testPickLimit() {
        let today = date(2026, 12, 9, 10)
        let plays: [(key: String, at: Date)] = ["a", "b", "c"].map { (key: $0, at: date(2025, 12, 9)) }
        let out = OnThisDay.pick(plays: plays, today: today, calendar: cal, limit: 2)
        XCTAssertEqual(out.map { $0.key }, ["a", "b"])
    }
}
