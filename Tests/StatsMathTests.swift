import XCTest
@testable import GufyPlayer

final class StatsMathTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone)!
        cal.firstWeekday = 2      // weeks start on Monday
        return cal
    }

    private func date(_ seconds: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }

    // MARK: days

    func testDayIndexCountsFromYear2000() {
        let utc = calendar("UTC")
        XCTAssertEqual(StatsMath.dayIndex(date(946_684_800), calendar: utc), 0)       // 2000-01-01
        XCTAssertEqual(StatsMath.dayIndex(date(1_704_067_200), calendar: utc), 8766)  // 2024-01-01 00:00 UTC
        XCTAssertEqual(StatsMath.dayIndex(text: "2024-01-01", calendar: utc), 8766)
        XCTAssertNil(StatsMath.dayIndex(text: "nonsense", calendar: utc))
    }

    func testTheDayChangesAtLocalMidnight() {
        // 2024-01-03 23:30 UTC is still Wednesday in UTC but already Thursday 08:30 in Tokyo (UTC+9).
        let moment = date(1_704_324_600)
        XCTAssertEqual(StatsMath.dayIndex(moment, calendar: calendar("UTC")), 8768)
        XCTAssertEqual(StatsMath.dayIndex(moment, calendar: calendar("Asia/Tokyo")), 8769)
        XCTAssertEqual(StatsMath.weekdayIndex(moment, calendar: calendar("UTC")), 2)          // Wednesday
        XCTAssertEqual(StatsMath.weekdayIndex(moment, calendar: calendar("Asia/Tokyo")), 3)   // Thursday
    }

    func testWeekdayIndexRunsMondayToSunday() {
        let utc = calendar("UTC")
        XCTAssertEqual(StatsMath.weekdayIndex(date(1_704_067_200), calendar: utc), 0)   // Mon 2024-01-01
        XCTAssertEqual(StatsMath.weekdayIndex(date(1_704_671_940), calendar: utc), 6)   // Sun 2024-01-07
    }

    // MARK: streaks

    func testStreakEndingToday() {
        let result = StatsMath.streaks(days: [10, 11, 12], today: 12)
        XCTAssertEqual(result.current, 3)
        XCTAssertEqual(result.best, 3)
    }

    func testStreakStaysAliveWhenTodayHasNoPlayYet() {
        let result = StatsMath.streaks(days: [10, 11, 12], today: 13)
        XCTAssertEqual(result.current, 3)
    }

    func testStreakIsBrokenAfterAMissedDay() {
        let result = StatsMath.streaks(days: [10, 11, 12], today: 14)
        XCTAssertEqual(result.current, 0)
        XCTAssertEqual(result.best, 3)
    }

    func testBestStreakCanBeOlderThanTheCurrentOne() {
        let result = StatsMath.streaks(days: [1, 2, 3, 5, 6, 7, 8, 10], today: 10)
        XCTAssertEqual(result.current, 1)
        XCTAssertEqual(result.best, 4)
    }

    func testNoDaysMeansNoStreak() {
        let result = StatsMath.streaks(days: [], today: 5)
        XCTAssertEqual(result.current, 0)
        XCTAssertEqual(result.best, 0)
    }

    // MARK: ranking and totals

    func testRankingGoesByPlaysThenSecondsThenName() {
        let ranked = StatsMath.rank([
            "b": (plays: 2, seconds: 100),
            "a": (plays: 2, seconds: 100),
            "c": (plays: 2, seconds: 300),
            "d": (plays: 9, seconds: 1)
        ])
        XCTAssertEqual(ranked.map { $0.id }, ["d", "c", "a", "b"])
    }

    func testComputeAddsArchiveAndRecentPlays() {
        let utc = calendar("UTC")
        // "now" is Wednesday 2024-01-10 12:00 UTC; the week started Monday 2024-01-08 00:00 UTC.
        let now = date(1_704_888_000)
        let records = [
            PlayRecord(time: 1_704_671_940, track: "A", album: "X", artist: "P", seconds: 100),  // Sun Jan 7 23:59
            PlayRecord(time: 1_704_672_000, track: "A", album: "X", artist: "P", seconds: 200),  // Mon Jan 8 00:00
            PlayRecord(time: 1_704_877_200, track: "B", album: "Y", artist: "P", seconds: 50)    // Wed Jan 10 09:00
        ]
        let archive = HistoryArchive(
            rows: [.init(track: "C", album: "Z", artist: "Q", plays: 5, seconds: 1000)],
            days: ["2023-12-01", "2024-01-09"])
        let stats = StatsMath.compute(records: records, archive: archive, now: now, calendar: utc)

        XCTAssertEqual(stats.allPlays, 8)
        XCTAssertEqual(stats.allSeconds, 1350)
        XCTAssertEqual(stats.weekPlays, 2)       // the Sunday play is last week; Monday 00:00 is this week
        XCTAssertEqual(stats.weekSeconds, 250)
        XCTAssertEqual(stats.topSongs.map { $0.id }, ["C", "A", "B"])
        XCTAssertEqual(stats.topArtists.map { $0.id }, ["Q", "P"])
        XCTAssertEqual(stats.topArtists.last?.plays, 3)
        XCTAssertEqual(stats.topAlbums.map { $0.id }, ["Z", "X", "Y"])
        XCTAssertEqual(stats.grid[6][23], 1)     // Sunday 23:00
        XCTAssertEqual(stats.grid[0][0], 1)      // Monday 00:00
        XCTAssertEqual(stats.grid[2][9], 1)      // Wednesday 09:00
        XCTAssertEqual(stats.currentStreak, 4)   // Jan 7, 8, 9 (archive), 10
        XCTAssertEqual(stats.bestStreak, 4)
    }

    func testComputeOnNothingIsEmpty() {
        let stats = StatsMath.compute(records: [], archive: HistoryArchive(), now: date(1_704_888_000),
                                      calendar: calendar("UTC"))
        XCTAssertTrue(stats.isEmpty)
        XCTAssertEqual(stats.currentStreak, 0)
    }

    func testTimeText() {
        XCTAssertEqual(StatsMath.timeText(seconds: 0), "0m")
        XCTAssertEqual(StatsMath.timeText(seconds: 2520), "42m")
        XCTAssertEqual(StatsMath.timeText(seconds: 3600), "1h 00m")
        XCTAssertEqual(StatsMath.timeText(seconds: 43_500), "12h 05m")
    }
}
