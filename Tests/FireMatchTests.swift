import XCTest
@testable import GufyPlayer

// Batch 9a, L3: pins FireMatch. Skipped until L3 builds it.
final class FireMatchTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until L3") }

    private func hot(_ rank: Int, _ title: String, _ artist: String) -> HotSong {
        HotSong(rank: rank, title: title, artist: artist, plays: 10 * rank, listeners: rank)
    }

    func testFirstLine() {
        XCTAssertEqual(FireMatch.firstLine("  Woah \nalt"), "woah")
        XCTAssertEqual(FireMatch.firstLine("GRIND"), "grind")
        XCTAssertEqual(FireMatch.firstLine(""), "")
    }

    func testMatches() {
        let library = [
            Track(key: "1", title: "Woah", artist: "Yeat"),
            Track(key: "2", title: "woah ", artist: "Drake"),
            Track(key: "3", title: "Out the Way", artist: "Various Artists", trackArtist: "Yeat & Drake"),
            Track(key: "4", title: "Grind", artist: "Yeat"),
            Track(key: "5", title: "Nameless", artist: "Yeat"),
        ]
        let list = [hot(1, "Woah", "Yeat"), hot(2, "Out the Way", "Yeat"), hot(3, "Grind", "Someone Else"),
                    hot(4, "Nameless", "")]
        let found = FireMatch.matches(list, library: library)
        XCTAssertEqual(found["1"], list[0])
        XCTAssertNil(found["2"])                 // same title, another artist
        XCTAssertEqual(found["3"], list[1])      // the song's own credit names the artist
        XCTAssertNil(found["4"])
        XCTAssertNil(found["5"])                 // an empty artist never matches
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(FireMatch.matches([], library: library), [:])
    }

    func testFirstMatchingHotSongWins() {
        let library = [Track(key: "1", title: "Woah", artist: "Yeat")]
        let list = [hot(1, "Woah", "Drake"), hot(2, "Woah", "Yeat"), hot(3, "Woah", "yeat")]
        XCTAssertEqual(FireMatch.matches(list, library: library)["1"], list[1])
    }

    func testIsDue() {
        XCTAssertTrue(FireMatch.isDue(fetchedAt: nil, now: 0, loading: false))
        XCTAssertFalse(FireMatch.isDue(fetchedAt: 100, now: 699, loading: false))
        XCTAssertTrue(FireMatch.isDue(fetchedAt: 100, now: 700, loading: false))
        XCTAssertTrue(FireMatch.isDue(fetchedAt: 100, now: 50, loading: false))
        XCTAssertFalse(FireMatch.isDue(fetchedAt: nil, now: 0, loading: true))
    }
}
