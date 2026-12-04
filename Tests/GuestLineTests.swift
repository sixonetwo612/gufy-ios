import XCTest
@testable import GufyPlayer

final class GuestLineTests: XCTestCase {
    private func line(_ song: String, album: String = "Main Artist", title: String = "Song") -> String {
        GuestLine.text(songArtist: song, albumArtist: album, title: title)
    }

    func testNoGuests() {
        XCTAssertEqual(line(""), "")
        XCTAssertEqual(line("Main Artist"), "")
        XCTAssertEqual(line("main artist"), "")
        XCTAssertEqual(line("MAIN ARTIST"), "")
    }

    func testOneGuest() {
        XCTAssertEqual(line("Main Artist & Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist feat. Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist ft. Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist featuring Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist (feat. Guest)"), "feat. Guest")
        XCTAssertEqual(line("Main Artist; Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist / Guest"), "feat. Guest")
        XCTAssertEqual(line("Main Artist x Guest"), "feat. Guest")
        XCTAssertEqual(line("Guest & Main Artist"), "feat. Guest")
    }

    func testSeveralGuests() {
        XCTAssertEqual(line("Main Artist, Guest One, Guest Two"), "feat. Guest One, Guest Two")
        XCTAssertEqual(line("Main Artist, Guest One & Guest Two"), "feat. Guest One & Guest Two")
        XCTAssertEqual(line("Guest One, Main Artist, Guest Two"), "feat. Guest One, Guest Two")
    }

    func testAlbumArtistWithCommasAndAmpersand() {
        XCTAssertEqual(line("One, Two & Three & Guest", album: "One, Two & Three"), "feat. Guest")
    }

    func testWholeNamesOnly() {
        XCTAssertEqual(line("Main Artistry"), "Main Artistry")
    }

    func testAlbumArtistNotCredited() {
        XCTAssertEqual(line("Other Artist"), "Other Artist")
        XCTAssertEqual(line("Other Artist", album: "Various Artists"), "Other Artist")
        XCTAssertEqual(line("Other Artist", album: ""), "Other Artist")
    }

    func testAccentsAreIgnoredButSpellingKept() {
        XCTAssertEqual(line("Máin Artist & Gûest", album: "Main Artist"), "feat. Gûest")
    }

    func testTitleAlreadySaysIt() {
        XCTAssertEqual(line("Main Artist & Guest", title: "Song (feat. Guest)"), "")
        XCTAssertEqual(line("Main Artist & Guest", title: "Guest Room"), "feat. Guest")
    }
}
