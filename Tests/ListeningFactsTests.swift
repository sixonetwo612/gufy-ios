import XCTest
@testable import GufyPlayer

// Pins the rules of Core/ListeningFacts.swift (batch 7). Expected values are worked out by hand; do not change them.
final class ListeningFactsTests: XCTestCase {
    // Remove the call to this from each test once ListeningFacts is built.
    private func skipUntilBuilt() throws {
        throw XCTSkip("batch 7 piece A (ListeningFacts) not built yet")
    }

    private func calendar(_ zone: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone)!
        cal.firstWeekday = 2
        return cal
    }

    private func date(_ seconds: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }

    private func play(_ time: Int, _ track: String, _ album: String, _ artist: String, _ seconds: Int) -> PlayRecord {
        PlayRecord(time: time, track: track, album: album, artist: artist, seconds: seconds)
    }

    // 2023-12-31 23:00 UTC (= 2024-01-01 08:00 in Tokyo)
    private lazy var r1 = play(1_704_063_600, "s1", "a1", "Old", 100)
    // 2024-01-01 10:00 UTC
    private lazy var r2 = play(1_704_103_200, "s2", "a2", "New", 200)
    // 2024-01-02 10:00 UTC
    private lazy var r3 = play(1_704_189_600, "s2", "a2", "New", 200)
    // 2024-01-03 22:00 UTC (= 2024-01-04 07:00 in Tokyo)
    private lazy var r4 = play(1_704_319_200, "s1", "a1", "Old", 100)
    // 2024-03-10 10:00 UTC
    private lazy var r5 = play(1_710_064_800, "s3", "a3", "New", 300)
    // 2025-01-01 00:30 UTC
    private lazy var r6 = play(1_735_691_400, "s4", "a4", "Next", 50)
    private var all: [PlayRecord] { [r1, r2, r3, r4, r5, r6] }

    // MARK: year in review

    func testYearReviewInUTC() throws {
        try skipUntilBuilt()
        let review = try XCTUnwrap(ListeningFacts.yearReview(year: 2024, records: all, archive: HistoryArchive(),
                                                             calendar: calendar("UTC")))
        XCTAssertEqual(review.year, 2024)
        XCTAssertEqual(review.plays, 4)
        XCTAssertEqual(review.seconds, 800)
        XCTAssertEqual(review.minutes, 13)
        XCTAssertEqual(review.daysListened, 4)
        XCTAssertEqual(review.bestStreak, 3, "1-3 Jan; 31 Dec 2023 is not part of 2024")
        XCTAssertEqual(review.topArtists, [RankedItem(id: "New", plays: 3, seconds: 700),
                                           RankedItem(id: "Old", plays: 1, seconds: 100)])
        XCTAssertEqual(review.topSongs.map { $0.id }, ["s2", "s3", "s1"], "plays, then seconds")
        XCTAssertEqual(review.topAlbums.map { $0.id }, ["a2", "a3", "a1"])
        XCTAssertEqual(review.months, [500, 0, 300, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(review.topMonth, 1)
        XCTAssertEqual(review.newArtists, 1, "New starts in 2024; Old was first heard in 2023")
        XCTAssertEqual(review.firstSong, r2)
        XCTAssertEqual(review.busiestHour, 10)
    }

    func testYearReviewFollowsTheLocalYear() throws {
        try skipUntilBuilt()
        let review = try XCTUnwrap(ListeningFacts.yearReview(year: 2024, records: all, archive: HistoryArchive(),
                                                             calendar: calendar("Asia/Tokyo")))
        XCTAssertEqual(review.plays, 5, "r1 is already 2024 in Tokyo, r6 is 2025 there too")
        XCTAssertEqual(review.seconds, 900)
        XCTAssertEqual(review.daysListened, 4, "1, 2 and 4 Jan, 10 Mar")
        XCTAssertEqual(review.bestStreak, 2)
        XCTAssertEqual(review.newArtists, 2)
        XCTAssertEqual(review.firstSong, r1)
        XCTAssertEqual(review.busiestHour, 19, "r2, r3 and r5 are at 19:00 in Tokyo")
    }

    func testYearReviewOfAnEmptyYearIsNil() throws {
        try skipUntilBuilt()
        XCTAssertNil(ListeningFacts.yearReview(year: 2022, records: all, archive: HistoryArchive(), calendar: calendar("UTC")))
        XCTAssertNil(ListeningFacts.yearReview(year: 2024, records: [], archive: HistoryArchive(), calendar: calendar("UTC")))
    }

    func testArchivedArtistsAreNotNew() throws {
        try skipUntilBuilt()
        var archive = HistoryArchive()
        archive.rows = [.init(track: "s9", album: "a9", artist: "New", plays: 2, seconds: 400, first: nil)]
        let review = try XCTUnwrap(ListeningFacts.yearReview(year: 2024, records: all, archive: archive,
                                                             calendar: calendar("UTC")))
        XCTAssertEqual(review.newArtists, 0)
        XCTAssertEqual(review.plays, 4, "archive plays are not part of a year")
    }

    func testYearsWithPlays() throws {
        try skipUntilBuilt()
        XCTAssertEqual(ListeningFacts.yearsWithPlays(records: all, calendar: calendar("UTC")), [2025, 2024, 2023])
        XCTAssertEqual(ListeningFacts.yearsWithPlays(records: all, calendar: calendar("Asia/Tokyo")), [2025, 2024])
        XCTAssertEqual(ListeningFacts.yearsWithPlays(records: [], calendar: calendar("UTC")), [])
    }

    func testReviewSeason() throws {
        try skipUntilBuilt()
        let utc = calendar("UTC")
        XCTAssertEqual(ListeningFacts.reviewSeason(now: date(1_734_220_800), calendar: utc), 2024)   // 2024-12-15
        XCTAssertEqual(ListeningFacts.reviewSeason(now: date(1_737_331_200), calendar: utc), 2024)   // 2025-01-20
        XCTAssertNil(ListeningFacts.reviewSeason(now: date(1_738_368_000), calendar: utc))           // 2025-02-01
        XCTAssertNil(ListeningFacts.reviewSeason(now: date(1_733_007_600), calendar: utc))           // 2024-11-30 23:00
        XCTAssertEqual(ListeningFacts.reviewSeason(now: date(1_733_007_600), calendar: calendar("Asia/Tokyo")), 2024,
                       "already 1 Dec 08:00 in Tokyo")
    }

    // MARK: first heard

    func testFirstHeardTakesTheEarliestPlay() throws {
        try skipUntilBuilt()
        var archive = HistoryArchive()
        archive.rows = [.init(track: "s9", album: "a9", artist: "Gone", plays: 3, seconds: 600, first: nil),
                        .init(track: "s1", album: "a1", artist: "Old", plays: 2, seconds: 200, first: 1_600_000_000)]
        let index = ListeningFacts.firstHeard(records: all, archive: archive)
        XCTAssertEqual(index.songs["s1"], .at(1_600_000_000))
        XCTAssertEqual(index.songs["s2"], .at(r2.time))
        XCTAssertEqual(index.songs["s4"], .at(r6.time))
        XCTAssertEqual(index.songs["s9"], .longAgo)
        XCTAssertNil(index.songs["nope"])
        XCTAssertEqual(index.albums["a1"], .at(1_600_000_000))
        XCTAssertEqual(index.albums["a3"], .at(r5.time))
        XCTAssertEqual(index.artists["Old"], .at(1_600_000_000))
        XCTAssertEqual(index.artists["New"], .at(r2.time))
        XCTAssertEqual(index.artists["Gone"], .longAgo)
    }

    func testAnUndatedArchiveRowMakesItLongAgo() throws {
        try skipUntilBuilt()
        var archive = HistoryArchive()
        archive.rows = [.init(track: "s8", album: "a2", artist: "New", plays: 1, seconds: 100, first: nil)]
        let index = ListeningFacts.firstHeard(records: all, archive: archive)
        XCTAssertEqual(index.artists["New"], .longAgo)
        XCTAssertEqual(index.albums["a2"], .longAgo)
        XCTAssertEqual(index.songs["s2"], .at(r2.time), "the song itself was never archived")
    }

    func testArtistCount() throws {
        try skipUntilBuilt()
        var archive = HistoryArchive()
        archive.rows = [.init(track: "s9", album: "a9", artist: "Gone", plays: 3, seconds: 600, first: nil),
                        .init(track: "s0", album: "a0", artist: "", plays: 1, seconds: 10, first: nil)]
        XCTAssertEqual(ListeningFacts.artistCount(records: all, archive: archive), 4, "Old, New, Next, Gone; no empty name")
        XCTAssertEqual(ListeningFacts.artistCount(records: [], archive: HistoryArchive()), 0)
    }

    // MARK: artist stats

    // 2024-03-15 12:00 UTC
    private let march15 = 1_710_504_000

    func testArtistListening() throws {
        try skipUntilBuilt()
        let records = [r1, r2, r3, r4, r5]
        let facts = ListeningFacts.artist("New", records: records, archive: HistoryArchive(), now: date(march15),
                                          calendar: calendar("UTC"))
        XCTAssertEqual(facts.plays, 3)
        XCTAssertEqual(facts.seconds, 700)
        XCTAssertEqual(facts.rank, 1)
        XCTAssertEqual(facts.firstHeard, .at(r2.time))
        XCTAssertEqual(facts.lastPlayed, r5.time)
        XCTAssertEqual(facts.topSong, RankedItem(id: "s2", plays: 2, seconds: 400))
        XCTAssertEqual(facts.months, [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 1], "Apr 2023 ... Mar 2024")
    }

    func testArtistListeningCountsTheArchive() throws {
        try skipUntilBuilt()
        var archive = HistoryArchive()
        archive.rows = [.init(track: "s1", album: "a1", artist: "Old", plays: 2, seconds: 200, first: 1_600_000_000)]
        let records = [r1, r2, r3, r4, r5]
        let old = ListeningFacts.artist("Old", records: records, archive: archive, now: date(march15),
                                        calendar: calendar("UTC"))
        XCTAssertEqual(old.plays, 4)
        XCTAssertEqual(old.seconds, 400)
        XCTAssertEqual(old.rank, 1, "4 plays beat New's 3")
        XCTAssertEqual(old.firstHeard, .at(1_600_000_000))
        XCTAssertEqual(old.lastPlayed, r4.time)
        XCTAssertEqual(old.topSong, RankedItem(id: "s1", plays: 4, seconds: 400))
        XCTAssertEqual(old.months, [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0], "r1 is December, r4 January; archive not in months")
        let new = ListeningFacts.artist("New", records: records, archive: archive, now: date(march15),
                                        calendar: calendar("UTC"))
        XCTAssertEqual(new.rank, 2)
    }

    func testUnknownArtist() throws {
        try skipUntilBuilt()
        let facts = ListeningFacts.artist("Nobody", records: all, archive: HistoryArchive(), now: date(march15),
                                          calendar: calendar("UTC"))
        XCTAssertEqual(facts, ArtistListening())
    }

    // MARK: milestones

    private func stats(plays: Int, seconds: Int, best: Int) -> ListeningStats {
        var s = ListeningStats()
        s.allPlays = plays
        s.allSeconds = seconds
        s.bestStreak = best
        return s
    }

    func testMilestoneTitles() {
        XCTAssertEqual(Milestone(kind: .plays, value: 100).title, "100 plays")
        XCTAssertEqual(Milestone(kind: .plays, value: 1000).title, "1,000 plays")
        XCTAssertEqual(Milestone(kind: .plays, value: 25000).title, "25,000 plays")
        XCTAssertEqual(Milestone(kind: .hours, value: 10).title, "10 hours")
        XCTAssertEqual(Milestone(kind: .streak, value: 7).title, "7-day streak")
        XCTAssertEqual(Milestone(kind: .artists, value: 25).title, "25 artists")
        XCTAssertEqual(Milestone(kind: .plays, value: 1000).id, "plays.1000")
        XCTAssertEqual(Milestone.grouped(1_234_567), "1,234,567")
    }

    func testMilestonesReachedAndNext() throws {
        try skipUntilBuilt()
        let s = stats(plays: 523, seconds: 10 * 3600 + 59, best: 30)
        XCTAssertEqual(ListeningFacts.reached(stats: s, artistCount: 24).map { $0.id },
                       ["plays.100", "plays.500", "hours.10", "streak.7", "streak.30"])
        XCTAssertEqual(ListeningFacts.next(stats: s, artistCount: 24).map { $0.id },
                       ["plays.1000", "hours.50", "streak.100", "artists.25"])
        XCTAssertEqual(ListeningFacts.reached(stats: ListeningStats(), artistCount: 0), [])
        XCTAssertEqual(ListeningFacts.next(stats: ListeningStats(), artistCount: 0).map { $0.id },
                       ["plays.100", "hours.10", "streak.7", "artists.25"])
    }

    func testTheTopRungHasNoNext() throws {
        try skipUntilBuilt()
        let s = stats(plays: 30_000, seconds: 9 * 3600, best: 400)
        XCTAssertEqual(ListeningFacts.next(stats: s, artistCount: 25).map { $0.id }, ["hours.10", "artists.50"])
        XCTAssertEqual(ListeningFacts.reached(stats: s, artistCount: 25).filter { $0.kind == .plays }.count, 7)
        XCTAssertEqual(ListeningFacts.reached(stats: s, artistCount: 25).filter { $0.kind == .hours }.count, 0,
                       "8.99 hours is not 10")
    }
}
