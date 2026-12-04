import XCTest
@testable import GufyPlayer

final class CoverRoutesTests: XCTestCase {
    private func song(_ key: String, artist: String = "Ada", albumKey: String = "a1") -> Track {
        return Track(key: key, title: "Song \(key)", artist: artist, album: "Album", albumKey: albumKey)
    }

    func testFindsTheAlbumThatListsTheSong() {
        let track = song("1")
        let albums = LibraryIndex.groupAlbums([track, song("2")])
        XCTAssertEqual(CoverRoutes.albumID(for: track, albums: albums), "a1")
    }

    func testUnknownAlbumIsNil() {
        let albums = LibraryIndex.groupAlbums([song("9", albumKey: "other")])
        XCTAssertNil(CoverRoutes.albumID(for: song("1", albumKey: "a1"), albums: albums))
    }

    func testNoAlbumsIsNil() {
        XCTAssertNil(CoverRoutes.albumID(for: song("1"), albums: []))
    }

    func testFindsTheArtistByAlbumArtist() {
        let albums = LibraryIndex.groupAlbums([song("1", artist: "Ada")])
        let artists = [Artist(name: "Ada", albums: albums)]
        XCTAssertEqual(CoverRoutes.artistName(for: song("1", artist: "Ada"), artists: artists), "Ada")
    }

    func testMissingArtistIsNil() {
        let artists = [Artist(name: "Ada", albums: [])]
        XCTAssertNil(CoverRoutes.artistName(for: song("1", artist: "Bob"), artists: artists))
        XCTAssertNil(CoverRoutes.artistName(for: song("1", artist: ""), artists: artists))
    }
}
