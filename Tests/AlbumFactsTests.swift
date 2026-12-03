import XCTest
@testable import GufyPlayer

// The "About this album" rows and the Feel-the-beat rule, plus reading the label from Plex's reply.
final class AlbumFactsTests: XCTestCase {
    private func song(_ key: String, year: Int?) -> Track {
        Track(key: key, title: "T\(key)", artist: "A", album: "B", albumKey: "9", year: year)
    }

    private func ids(_ rows: [AlbumFacts.Row]) -> [String] { rows.map { $0.id } }
    private func value(_ rows: [AlbumFacts.Row], _ id: String) -> String? { rows.first { $0.id == id }?.value }

    func testEverythingKnown() {
        let tracks = [song("1", year: 2019), song("2", year: 2019)]
        let rows = AlbumFacts.rows(tracks: tracks, plays: { $0.key == "1" ? 3 : 4 }, label: "Warp")
        XCTAssertEqual(ids(rows), ["year", "label", "songs", "plays"])
        XCTAssertEqual(value(rows, "year"), "2019")
        XCTAssertEqual(value(rows, "label"), "Warp")
        XCTAssertEqual(value(rows, "songs"), "2 songs")
        XCTAssertEqual(value(rows, "plays"), "7 plays")
    }

    func testMissingYearHidesTheRow() {
        let rows = AlbumFacts.rows(tracks: [song("1", year: nil), song("2", year: 0)], plays: { _ in 1 }, label: "X")
        XCTAssertEqual(ids(rows), ["label", "songs", "plays"])
    }

    func testMissingOrBlankLabelHidesTheRow() {
        let tracks = [song("1", year: 2000)]
        XCTAssertEqual(ids(AlbumFacts.rows(tracks: tracks, plays: { _ in 1 }, label: nil)), ["year", "songs", "plays"])
        XCTAssertEqual(ids(AlbumFacts.rows(tracks: tracks, plays: { _ in 1 }, label: "   ")), ["year", "songs", "plays"])
    }

    func testZeroPlays() {
        let rows = AlbumFacts.rows(tracks: [song("1", year: 2000)], plays: { _ in 0 }, label: nil)
        XCTAssertEqual(value(rows, "plays"), "Not played yet")
    }

    func testOneSongOnePlay() {
        let rows = AlbumFacts.rows(tracks: [song("1", year: 2000)], plays: { _ in 1 }, label: nil)
        XCTAssertEqual(value(rows, "songs"), "1 song")
        XCTAssertEqual(value(rows, "plays"), "1 play")
    }

    func testNothingKnownGivesNoRows() {
        XCTAssertEqual(AlbumFacts.rows(tracks: [], plays: { _ in 5 }, label: nil), [])
    }

    func testLabelFromPlexReply() {
        let reply: [String: Any] = ["MediaContainer": ["Metadata": [["studio": " Warp "]]]]
        XCTAssertEqual(PlexParse.albumLabel(reply), "Warp")
        XCTAssertNil(PlexParse.albumLabel(["MediaContainer": ["Metadata": [["title": "x"]]]]))
        XCTAssertNil(PlexParse.albumLabel(["MediaContainer": ["Metadata": [["studio": ""]]]]))
        XCTAssertNil(PlexParse.albumLabel([String: Any]()))
    }
}

final class BeatTapRuleTests: XCTestCase {
    func testRunsOnlyWhenEverythingAllows() {
        XCTAssertTrue(BeatTapRule.shouldRun(on: true, playing: true, inFront: true, lowPower: false, airPlay: false))
    }

    func testEachFlagStopsIt() {
        XCTAssertFalse(BeatTapRule.shouldRun(on: false, playing: true, inFront: true, lowPower: false, airPlay: false))
        XCTAssertFalse(BeatTapRule.shouldRun(on: true, playing: false, inFront: true, lowPower: false, airPlay: false))
        XCTAssertFalse(BeatTapRule.shouldRun(on: true, playing: true, inFront: false, lowPower: false, airPlay: false))
        XCTAssertFalse(BeatTapRule.shouldRun(on: true, playing: true, inFront: true, lowPower: true, airPlay: false))
        XCTAssertFalse(BeatTapRule.shouldRun(on: true, playing: true, inFront: true, lowPower: false, airPlay: true))
    }

    func testMinimumGapBetweenTaps() {
        XCTAssertTrue(BeatTapRule.mayTap(now: 10, last: nil))
        XCTAssertFalse(BeatTapRule.mayTap(now: 10.1, last: 10))
        XCTAssertFalse(BeatTapRule.mayTap(now: 10.2, last: 10))
        XCTAssertTrue(BeatTapRule.mayTap(now: 10.25, last: 10))
        XCTAssertTrue(BeatTapRule.mayTap(now: 12, last: 10))
    }
}
