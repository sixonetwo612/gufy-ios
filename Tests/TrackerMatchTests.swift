import XCTest
@testable import GufyPlayer

// Batch 9a, B2: pins TrackerMatch (desktop matching.rs likeness). Skipped until B2 builds it.
final class TrackerMatchTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B2") }

    private func track(_ key: String, _ title: String, artist: String = "Yeat", trackArtist: String = "") -> Track {
        Track(key: key, title: title, artist: artist, trackArtist: trackArtist)
    }

    func testWholeTitle() {
        XCTAssertEqual(TrackerMatch.wholeTitle("⭐  Big   Dog\nalt"), "big dog")
        XCTAssertEqual(TrackerMatch.wholeTitle("Café"), "cafe")
    }

    func testPlainWords() {
        XCTAssertEqual(TrackerMatch.plainWords("Grind (prod. Chris Lucci)"), ["grind"])
        XCTAssertEqual(TrackerMatch.plainWords("⭐ Big Dog - Woah [v2]"), ["woah"])
        XCTAssertEqual(TrackerMatch.plainWords("Café Nights!\nother name"), ["cafe", "nights"])
        XCTAssertEqual(TrackerMatch.plainWords("Out the Way (feat. (nested) X) Remix"), ["out", "the", "way", "remix"])
        XCTAssertEqual(TrackerMatch.plainWords("Song) Two"), ["song", "two"])
        XCTAssertEqual(TrackerMatch.plainWords("Intro - "), ["intro"])
        XCTAssertEqual(TrackerMatch.plainWords("(only brackets)"), [])
        XCTAssertEqual(TrackerMatch.plainWords(""), [])
    }

    func testLikeness() {
        XCTAssertEqual(TrackerMatch.likeness("Woah", "woah"), 100)
        XCTAssertEqual(TrackerMatch.likeness("⭐ Woah", "Woah"), 100)
        XCTAssertEqual(TrackerMatch.likeness("Woah (prod. X)", "Woah"), 98)
        XCTAssertEqual(TrackerMatch.likeness("Big Dog - Woah", "Woah"), 98)
        XCTAssertEqual(TrackerMatch.likeness("Get Busy", "Get Busy Remix"), 77)
        XCTAssertEqual(TrackerMatch.likeness("Money So Big", "Big Money"), 66)
        XCTAssertEqual(TrackerMatch.likeness("Money Big", "Big Money"), 97)
        XCTAssertEqual(TrackerMatch.likeness("Go Go", "Go"), 97)
        XCTAssertEqual(TrackerMatch.likeness("Up Off X", "Totally Different"), 0)
        XCTAssertEqual(TrackerMatch.likeness("", "Woah"), 0)
        XCTAssertEqual(TrackerMatch.likeness("(x)", "x"), 0)
    }

    func testArtistMatches() {
        XCTAssertTrue(TrackerMatch.artistMatches(track("1", "s"), artist: "yeat"))
        XCTAssertTrue(TrackerMatch.artistMatches(track("1", "s", artist: "Various Artists", trackArtist: "Yeat & Drake"),
                                                 artist: "Yeat"))
        XCTAssertTrue(TrackerMatch.artistMatches(track("1", "s", artist: "Lil Uzi Vert"), artist: "Uzi Vert"))
        XCTAssertTrue(TrackerMatch.artistMatches(track("1", "s", artist: "Beyoncé"), artist: "Beyonce"))
        XCTAssertFalse(TrackerMatch.artistMatches(track("1", "s", artist: "Yeat"), artist: "Ye"))
        XCTAssertFalse(TrackerMatch.artistMatches(track("1", "s", artist: "Ye"), artist: "Yeat"))
        XCTAssertFalse(TrackerMatch.artistMatches(track("1", "s"), artist: ""))
    }

    func testMatcherPicksBestOfTheArtist() {
        let tracks = [
            track("1", "Woah"),
            track("2", "Woah (Remix)"),
            track("3", "Hotline", artist: "Drake"),
            track("4", "Grind"),
            track("5", "Get Busy Remix"),
        ]
        let matcher = TrackerMatcher(artist: "Yeat", tracks: tracks)
        XCTAssertEqual(matcher.track(for: "⭐ Big Dog - Woah (prod. X)")?.key, "1")   // 98 twice: first wins
        XCTAssertEqual(matcher.track(for: "Grind\n(prod. Chris Lucci)")?.key, "4")
        XCTAssertNil(matcher.track(for: "Hotline"))                                  // another artist's song
        XCTAssertNil(matcher.track(for: "Get Busy"))                                  // 77 is too low
        XCTAssertNil(matcher.track(for: "Unknown Song"))
    }

    func testMatcherPrefersHigherOverFirst() {
        let matcher = TrackerMatcher(artist: "Yeat", tracks: [track("2", "Woah (Remix)"), track("1", "Woah")])
        XCTAssertEqual(matcher.track(for: "Woah")?.key, "1")
    }
}
