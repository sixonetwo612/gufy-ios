import XCTest
@testable import GufyPlayer

// The "Discover" and "Daily mix" mixes.
final class DiscoverMixTests: XCTestCase {
    private let zones = ["Pacific/Auckland", "America/Los_Angeles"]

    private func calendar(_ zone: String, firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // `artists` artists with `each` songs.
    private func library(artists: Int, each: Int) -> [Track] {
        (0..<artists).flatMap { a in
            (0..<each).map { n in Track(key: "\(a)-\(n)", title: "Tune \(a) \(n)", artist: "Band \(a)") }
        }
    }

    // The first two songs of every artist have been played a lot.
    private func history(_ tracks: [Track]) -> [String: TrackUsage] {
        var usage: [String: TrackUsage] = [:]
        for track in tracks where track.key.hasSuffix("-0") || track.key.hasSuffix("-1") {
            usage[track.key] = TrackUsage(last30: 0, old: 0, total: 5, lastPlayed: 1)
        }
        return usage
    }

    private func discover(_ tracks: [Track], _ date: Date, _ calendar: Calendar, usage: [String: TrackUsage] = [:],
                          likes: [String: Bool] = [:], suggest: SuggestLess = SuggestLess()) -> [String] {
        MixMath.discover(tracks: tracks, usage: usage, likes: likes, date: date, calendar: calendar, suggest: suggest)
    }

    private func daily(_ tracks: [Track], _ date: Date, _ calendar: Calendar, usage: [String: TrackUsage] = [:],
                       suggest: SuggestLess = SuggestLess()) -> [String] {
        MixMath.dailyMix(tracks: tracks, usage: usage, likes: [:], date: date, calendar: calendar, suggest: suggest)
    }

    private func artist(_ key: String) -> Substring { key.prefix(while: { $0 != "-" }) }

    private func assertSpaced(_ keys: [String], file: StaticString = #filePath, line: UInt = #line) {
        for (a, b) in zip(keys, keys.dropFirst()) {
            XCTAssertNotEqual(artist(a), artist(b), "\(a) then \(b)", file: file, line: line)
        }
    }

    // 27 December 2026 is a Sunday.
    func testDiscoverAndDailyMixKeepTheirOwnNames() {
        let names = ["discover": "Fresh finds", "daily": "Your day", "liked": "Pure hearts"]
        XCTAssertEqual(MixMath.shownName(id: "discover", title: "Discover", aiNames: names), "Discover")
        XCTAssertEqual(MixMath.shownName(id: "daily", title: "Daily mix", aiNames: names), "Daily mix")
        XCTAssertEqual(MixMath.shownName(id: "liked", title: "Liked songs", aiNames: names), "Pure hearts")
        XCTAssertEqual(MixMath.shownName(id: "onrepeat", title: "On repeat", aiNames: names), "On repeat")
        XCTAssertTrue(MixMath.keepsOwnName("daily"))
        XCTAssertFalse(MixMath.keepsOwnName("liked"))
    }

    func testDiscoverChangesAtTheStartOfTheLocalWeek() {
        let tracks = library(artists: 40, each: 5)
        for zone in zones {
            let cal = calendar(zone)
            let monday = discover(tracks, date(21, 0, 1, cal), cal)
            XCTAssertEqual(monday, discover(tracks, date(27, 23, 59, cal), cal), zone)
            XCTAssertNotEqual(monday, discover(tracks, date(28, 0, 1, cal), cal), zone)
            // A week that starts on Sunday turns over a day earlier.
            let sunday = calendar(zone, firstWeekday: 1)
            XCTAssertNotEqual(discover(tracks, date(26, 23, 59, sunday), sunday),
                              discover(tracks, date(27, 0, 1, sunday), sunday), zone)
        }
    }

    func testDailyMixChangesAtLocalMidnight() {
        let tracks = library(artists: 20, each: 5)
        let usage = history(tracks)
        for zone in zones {
            let cal = calendar(zone)
            let early = daily(tracks, date(27, 0, 1, cal), cal, usage: usage)
            XCTAssertEqual(early, daily(tracks, date(27, 23, 59, cal), cal, usage: usage), zone)
            XCTAssertNotEqual(early, daily(tracks, date(28, 0, 1, cal), cal, usage: usage), zone)
        }
    }

    func testSameInputsGiveTheSameSongsWhateverTheLibraryOrder() {
        let tracks = library(artists: 40, each: 5)
        let cal = calendar(zones[0])
        let now = date(27, 12, 0, cal)
        XCTAssertEqual(discover(tracks, now, cal), discover(tracks.reversed(), now, cal))
        XCTAssertEqual(daily(tracks, now, cal, usage: history(tracks)),
                       daily(tracks, now, cal, usage: history(tracks)))
    }

    func testDiscoverHasOnlyNewSongsAndAtMostThreePerArtist() {
        let tracks = library(artists: 40, each: 8)
        let cal = calendar(zones[0])
        let usage = history(tracks)
        let keys = discover(tracks, date(27, 12, 0, cal), cal, usage: usage, likes: ["3-4": true])
        XCTAssertEqual(keys.count, 50)
        XCTAssertEqual(Set(keys).count, 50)
        XCTAssertTrue(keys.allSatisfy { usage[$0] == nil && $0 != "3-4" })
        XCTAssertTrue(Dictionary(grouping: keys, by: artist).values.allSatisfy { $0.count <= 3 })
        // With only two artists the limit gives way, so the mix is still full.
        XCTAssertEqual(discover(library(artists: 2, each: 40), date(27, 12, 0, cal), cal).count, 50)
    }

    func testDiscoverLeansTowardsFavouriteArtists() {
        let tracks = library(artists: 100, each: 12)
        let cal = calendar(zones[0])
        var usage: [String: TrackUsage] = [:]
        for a in 0..<5 { usage["\(a)-0"] = TrackUsage(last30: 0, old: 0, total: 30, lastPlayed: 1) }
        let keys = discover(tracks, date(27, 12, 0, cal), cal, usage: usage)
        for a in 0..<5 {
            XCTAssertEqual(keys.filter { artist($0) == "\(a)" }.count, 3, "favourite artist \(a)")
        }
    }

    func testDailyMixIsMostlyFamiliarAndSpaced() {
        let tracks = library(artists: 30, each: 6)
        let cal = calendar(zones[0])
        let usage = history(tracks)      // 60 familiar songs
        for day in 20...27 {
            let keys = daily(tracks, date(day, 12, 0, cal), cal, usage: usage)
            XCTAssertEqual(keys.count, 50)
            XCTAssertEqual(Set(keys).count, 50)
            XCTAssertEqual(keys.filter { usage[$0] == nil }.count, 10)
            assertSpaced(keys)
        }
    }

    func testOneBigArtistIsStillSpacedWhenItCanBe() {
        // Half of the 40 songs are by one artist: they have to take every other place.
        let solos: [Track] = (1...20).map { Track(key: "\($0)-9", title: "Solo \($0)", artist: "Solo \($0)") }
        let tracks = library(artists: 1, each: 20) + solos
        let cal = calendar(zones[0])
        for day in 20...27 {
            let keys = daily(tracks, date(day, 12, 0, cal), cal)
            XCTAssertEqual(keys.count, 40)
            assertSpaced(keys)
        }
    }

    func testHeldBackSongsStayOut() {
        let tracks = library(artists: 5, each: 6)
        let cal = calendar(zones[0])
        let now = date(27, 12, 0, cal)
        var never = SuggestLess()
        for track in tracks.prefix(6) {
            never.set(key: SuggestLess.key(for: track), title: track.title, artist: track.artist, level: .never, added: 0)
        }
        XCTAssertEqual(discover(tracks, now, cal, suggest: never).count, 24)
        XCTAssertFalse(discover(tracks, now, cal, suggest: never).contains { artist($0) == "0" })
        XCTAssertEqual(daily(tracks, now, cal, suggest: never).count, 24)
        XCTAssertFalse(daily(tracks, now, cal, suggest: never).contains { artist($0) == "0" })
    }

    func testSuggestLessComesBackOneDayInThree() {
        let tracks = library(artists: 20, each: 1)
        let cal = calendar(zones[0])
        var less = SuggestLess()
        less.set(key: SuggestLess.key(for: tracks[0]), title: tracks[0].title, artist: tracks[0].artist,
                 level: .less, added: 0)
        let days = (21...23).filter { daily(tracks, date($0, 12, 0, cal), cal, suggest: less).contains("0-0") }
        XCTAssertEqual(days.count, 1)
    }

    func testEmptyAndSmallLibraries() {
        let cal = calendar(zones[0])
        let now = date(27, 12, 0, cal)
        XCTAssertEqual(discover([], now, cal), [])
        XCTAssertEqual(daily([], now, cal), [])
        XCTAssertEqual(daily(library(artists: 1, each: 1), now, cal), ["0-0"])
        let stamp = Int(now.timeIntervalSince1970)
        let nine = MixMath.build(tracks: library(artists: 9, each: 1), usage: [:], likes: [:], now: stamp, calendar: cal)
        XCTAssertEqual(nine.map(\.id), [])
        let ten = MixMath.build(tracks: library(artists: 10, each: 1), usage: [:], likes: [:], now: stamp, calendar: cal)
        XCTAssertEqual(ten.map(\.id), ["daily", "discover"])
        XCTAssertEqual(ten.map(\.blurb), ["New every day.", "Songs you have never played. New every Monday."])
    }

    func testSavedMixesAreRebuiltAfterMidnightAndAfterAnUpdate() {
        for zone in zones {
            let cal = calendar(zone)
            let built = Int(date(27, 23, 50, cal).timeIntervalSince1970)
            let cache = MixCache(builtAt: built, mixes: [], radioAvailable: nil, version: MixSchedule.version)
            XCTAssertFalse(MixSchedule.isOutdated(cache, now: built + 300, calendar: cal), zone)
            XCTAssertTrue(MixSchedule.isOutdated(cache, now: built + 900, calendar: cal), zone)
            let old = MixCache(builtAt: built, mixes: [], radioAvailable: nil)
            XCTAssertTrue(MixSchedule.isOutdated(old, now: built + 300, calendar: cal), zone)
        }
    }

    func testTwentyThousandSongsAreQuick() {
        let tracks = FakeLibrary.big(count: 20_000).tracks
        var usage: [String: TrackUsage] = [:]
        for track in tracks.enumerated() where track.offset % 3 == 0 {
            usage[track.element.key] = TrackUsage(last30: 1, old: 1, total: 3, lastPlayed: 1)
        }
        let cal = calendar(zones[0])
        let start = Date()
        let keys = discover(tracks, date(27, 12, 0, cal), cal, usage: usage)
        let mix = daily(tracks, date(27, 12, 0, cal), cal, usage: usage)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(keys.count, 50)
        XCTAssertEqual(mix.count, 50)
    }
}
