import XCTest
@testable import GufyPlayer

// Pins the booklet's words (Sources/Core/BookletText.swift and SkinText.bookletLine).
final class BookletTextTests: XCTestCase {

    private func track(_ key: String, title: String = "Song", artist: String = "A", trackArtist: String = "",
                       album: String = "B", albumKey: String = "9", number: Int? = nil, durationMs: Int? = nil,
                       codec: String = "", container: String = "", bitDepth: Int? = nil,
                       samplingRate: Int? = nil, year: Int? = nil) -> Track {
        Track(key: key, title: title, artist: artist, trackArtist: trackArtist, album: album, albumKey: albumKey,
              number: number, durationMs: durationMs, container: container, codec: codec,
              bitDepth: bitDepth, samplingRate: samplingRate, thumb: "/t/\(key)", year: year)
    }

    private func sheetSong(_ title: String, row: Int) -> TrackerSong {
        TrackerSong(title: title, displayTitle: title, emoji: nil, length: nil, leakDate: nil, kind: nil,
                    tags: [], notes: "", link: nil, playableLink: nil, row: row, cells: [])
    }

    func testBookletLine() {
        XCTAssertEqual(SkinText.bookletLine(covers: 7, story: true, credits: true), "Booklet: 7 covers, the era story, credits")
        XCTAssertEqual(SkinText.bookletLine(covers: 1, story: true, credits: false), "Booklet: 1 cover, the era story")
        XCTAssertEqual(SkinText.bookletLine(covers: 4, story: false, credits: true), "Booklet: 4 covers, credits")
        XCTAssertEqual(SkinText.bookletLine(covers: 2, story: false, credits: false), "Booklet: 2 covers")
        XCTAssertNil(SkinText.bookletLine(covers: 1, story: false, credits: false))
        XCTAssertNil(SkinText.bookletLine(covers: 0, story: false, credits: false))
        XCTAssertEqual(SkinText.bookletLine(covers: 0, story: true, credits: false), "Booklet: the era story")
    }

    func testParagraphs() {
        XCTAssertEqual(BookletText.paragraphs("A.\n\n B. "), ["A.", "B."])
        XCTAssertEqual(BookletText.paragraphs(""), [])
    }

    func testProducers() {
        XCTAssertEqual(BookletText.producers(in: "Grind\n(prod. Chris Lucci)"), "Chris Lucci")
        XCTAssertEqual(BookletText.producers(in: "Woah (Prod. A & B"), "A & B")
        XCTAssertNil(BookletText.producers(in: "Grind"))
        XCTAssertNil(BookletText.producers(in: "Grind (prod. )"))
    }

    func testCredits() {
        let tracks = [
            track("1", title: "Grind [V2]", artist: "Yeat", trackArtist: "Yeat & Drake"),
            track("2", title: "Plain", artist: "Yeat", trackArtist: ""),
            track("3", title: "Solo", artist: "Yeat", trackArtist: ""),
        ]
        let eraSongs = [sheetSong("Grind\n(prod. Chris Lucci)", row: 0), sheetSong("Solo (prod. BNYX)", row: 1)]
        let credits = BookletText.credits(tracks: tracks, albumArtist: "Yeat", eraSongs: eraSongs)
        XCTAssertEqual(credits.count, 2)
        XCTAssertEqual(credits[0], BookletCredit(id: "1", song: "Grind", line: "feat. Drake, prod. Chris Lucci"))
        XCTAssertEqual(credits[1], BookletCredit(id: "3", song: "Solo", line: "prod. BNYX"))
    }
}
