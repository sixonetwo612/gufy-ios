import XCTest
@testable import GufyPlayer

// The share link: what it holds, how it is read back, and how it finds the album.
final class GufyLinkTests: XCTestCase {
    private func album(_ id: String, _ title: String, _ artist: String, songs: [Track] = []) -> Album {
        Album(id: id, title: title, artist: artist, year: nil, thumb: nil, addedAt: 0, tracks: songs)
    }

    func testAlbumRoundTrip() {
        let link = GufyLink.album(title: "Record", artist: "Band")
        XCTAssertEqual(GufyLink.parse(link.url), link)
    }

    func testSongRoundTrip() {
        let link = GufyLink.song(title: "Song", artist: "Band", album: "Record")
        XCTAssertEqual(GufyLink.parse(link.url), link)
    }

    func testSpecialCharactersSurvive() {
        let link = GufyLink.song(title: "A & B #1 = ?", artist: "Sigur Rós", album: "Ü ber/alles")
        XCTAssertEqual(GufyLink.parse(link.url), link)
    }

    func testOtherSchemeIsRejected() {
        XCTAssertNil(GufyLink.parse(URL(string: "https://album?title=x")!))
    }

    func testUnknownHostIsRejected() {
        XCTAssertNil(GufyLink.parse(URL(string: "gufy://playlist?title=x")!))
    }

    func testEmptyTitleIsRejected() {
        XCTAssertNil(GufyLink.parse(URL(string: "gufy://album?title=&artist=x")!))
        XCTAssertNil(GufyLink.parse(URL(string: "gufy://song?artist=x")!))
    }

    func testLinkHoldsNoServerDetails() {
        let text = GufyLink.song(title: "Song", artist: "Band", album: "Record").url.absoluteString.lowercased()
        XCTAssertFalse(text.contains("token"))
        XCTAssertFalse(text.contains("http"))
        XCTAssertFalse(text.contains("32400"))
        XCTAssertTrue(text.hasPrefix("gufy://"))
    }

    func testLongNamesAreCut() {
        let long = String(repeating: "a", count: 500)
        guard case .album(let title, _)? = GufyLink.parse(GufyLink.album(title: long, artist: "x").url) else {
            return XCTFail("not parsed")
        }
        XCTAssertEqual(title.count, GufyLink.maxLength)
    }

    func testFindsExactTitleAndArtist() {
        let albums = [album("1", "Record", "Other"), album("2", "Record", "Band")]
        XCTAssertEqual(GufyLink.album(title: "Record", artist: "Band").findAlbum(in: albums)?.id, "2")
    }

    func testFallsBackToTitleOnly() {
        let albums = [album("1", "Record", "Someone")]
        XCTAssertEqual(GufyLink.album(title: "Record", artist: "Band").findAlbum(in: albums)?.id, "1")
    }

    func testSongLinkFindsItsAlbum() {
        let albums = [album("1", "Record", "Band")]
        XCTAssertEqual(GufyLink.song(title: "S", artist: "Band", album: "Record").findAlbum(in: albums)?.id, "1")
    }

    func testSongWithoutAlbumNameFindsAlbumHoldingIt() {
        let song = Track(key: "t", title: "Song", artist: "Band", album: "Record", albumKey: "2")
        let albums = [album("1", "Empty", "Band"), album("2", "Record", "Band", songs: [song])]
        XCTAssertEqual(GufyLink.song(title: "Song", artist: "Band", album: "").findAlbum(in: albums)?.id, "2")
    }

    func testAccentsAndCaseAreIgnored() {
        let albums = [album("1", "Café Déjà Vu", "Beyoncé")]
        XCTAssertEqual(GufyLink.album(title: "cafe deja vu ", artist: "BEYONCE").findAlbum(in: albums)?.id, "1")
    }

    func testNoMatchGivesNil() {
        XCTAssertNil(GufyLink.album(title: "Nope", artist: "x").findAlbum(in: [album("1", "Record", "Band")]))
    }
}
