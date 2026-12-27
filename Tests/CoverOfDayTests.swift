import XCTest
@testable import GufyPlayer

final class CoverOfDayTests: XCTestCase {
    private let keys = (1...20).map { "album-\($0)" }
    private let days = 738_000..<738_365

    func testNoAlbums() {
        XCTAssertNil(CoverOfDay.pick(keys: [], day: 738_000))
    }

    func testSameDaySameAlbumWhateverTheOrder() {
        for day in days {
            XCTAssertEqual(CoverOfDay.pick(keys: keys, day: day), CoverOfDay.pick(keys: keys.reversed(), day: day))
        }
    }

    func testNextDayIsAnotherAlbum() {
        for count in [2, 3, 5, 20] {
            let some = Array(keys.prefix(count))
            for day in days {
                XCTAssertNotEqual(CoverOfDay.pick(keys: some, day: day), CoverOfDay.pick(keys: some, day: day + 1),
                                  "\(count) albums, day \(day)")
            }
        }
    }

    func testAddingAnAlbumOnlyChangesDaysItWins() {
        for day in days {
            let after = CoverOfDay.pick(keys: keys + ["album-new"], day: day)
            if after != "album-new" { XCTAssertEqual(after, CoverOfDay.pick(keys: keys, day: day)) }
        }
    }

    func testEveryAlbumGetsADay() {
        XCTAssertEqual(Set(days.compactMap { CoverOfDay.pick(keys: keys, day: $0) }), Set(keys))
    }

    func testDayTurnsAtLocalMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func date(_ d: Int, _ h: Int, _ m: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
        }
        let morning = CoverOfDay.day(date(27, 0, 1), calendar: calendar)
        XCTAssertEqual(CoverOfDay.day(date(27, 23, 59), calendar: calendar), morning)
        XCTAssertEqual(CoverOfDay.day(date(28, 0, 1), calendar: calendar), morning + 1)
    }
}
