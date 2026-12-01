import XCTest
@testable import GufyPlayer

final class LibraryTests: XCTestCase {
    private func song(_ key: String, _ title: String, artist: String, album: String, albumKey: String,
                      number: Int?, disc: Int? = 1, year: Int? = nil, added: Int = 0) -> Track {
        return Track(key: key, title: title, artist: artist, album: album, albumKey: albumKey,
                     number: number, disc: disc, durationMs: 60_000, year: year, addedAt: added)
    }

    private var sample: [Track] {
        return [
            song("1", "Second", artist: "Zed", album: "Blue", albumKey: "b", number: 2, year: 2001, added: 10),
            song("2", "First", artist: "Zed", album: "Blue", albumKey: "b", number: 1, year: 2001, added: 10),
            song("3", "Disc two", artist: "Zed", album: "Blue", albumKey: "b", number: 1, disc: 2, added: 10),
            song("4", "Opener", artist: "Ábba", album: "alpha", albumKey: "a", number: 1, year: 1990, added: 30),
            song("5", "Old one", artist: "zed", album: "Amber", albumKey: "c", number: 1, year: 1995, added: 20),
        ]
    }

    func testSongsAreGroupedIntoAlbumsInOrder() {
        let index = LibraryIndex(library: MusicLibrary(tracks: sample, playlists: [], fetchedAt: Date()))
        XCTAssertEqual(index.albums.map { $0.title }, ["alpha", "Amber", "Blue"])
        let blue = index.albums[2]
        XCTAssertEqual(blue.tracks.map { $0.title }, ["First", "Second", "Disc two"])
        XCTAssertEqual(blue.year, 2001)
        XCTAssertEqual(blue.durationMs, 180_000)
    }

    func testAlbumsAreGroupedIntoArtists() {
        let index = LibraryIndex(library: MusicLibrary(tracks: sample, playlists: [], fetchedAt: Date()))
        // "Zed" and "zed" are one artist; "Ábba" sorts as "abba".
        XCTAssertEqual(index.artists.map { $0.name }, ["Ábba", "Zed"])
        XCTAssertEqual(index.artists[1].albums.map { $0.title }, ["Amber", "Blue"], "oldest first")
        XCTAssertEqual(index.artists[1].tracks.count, 4)
    }

    func testRecentlyAddedIsNewestFirst() {
        let index = LibraryIndex(library: MusicLibrary(tracks: sample, playlists: [], fetchedAt: Date()))
        XCTAssertEqual(index.recentlyAdded.map { $0.title }, ["alpha", "Amber", "Blue"])
    }

    func testAlbumWithoutKeyIsGroupedByArtistAndTitle() {
        let tracks = [
            song("1", "A", artist: "X", album: "Same", albumKey: "", number: 1),
            song("2", "B", artist: "X", album: "Same", albumKey: "", number: 2),
            song("3", "C", artist: "Y", album: "Same", albumKey: "", number: 1),
        ]
        XCTAssertEqual(LibraryIndex.groupAlbums(tracks).count, 2)
    }

    func testSearchIgnoresCaseAndAccents() {
        let index = LibraryIndex(library: MusicLibrary(tracks: sample, playlists: [], fetchedAt: Date()))
        let abba = index.search("abba")
        XCTAssertEqual(abba.artists.map { $0.name }, ["Ábba"])
        XCTAssertEqual(abba.albums.map { $0.title }, ["alpha"])
        XCTAssertEqual(abba.tracks.map { $0.title }, ["Opener"])
        let blue = index.search("  BLUE ")
        XCTAssertEqual(blue.albums.map { $0.title }, ["Blue"])
        XCTAssertEqual(blue.tracks.count, 3)
        XCTAssertTrue(index.search("").isEmpty)
        XCTAssertTrue(index.search("nothing like this").isEmpty)
    }

    func testFakeLibraryIsFull() {
        let index = LibraryIndex(library: FakeLibrary.make())
        XCTAssertEqual(index.albums.count, 8)
        XCTAssertEqual(index.artists.count, 6)
        XCTAssertEqual(index.playlists.count, 2)
        XCTAssertFalse(index.search("night").isEmpty)
        XCTAssertFalse(index.search("cafe").albums.isEmpty)
    }

    func testDurationText() {
        XCTAssertEqual(Format.duration(ms: 183_500), "3:03")
        XCTAssertEqual(Format.duration(ms: 59_000), "0:59")
        XCTAssertEqual(Format.duration(ms: 3_725_000), "1:02:05")
        XCTAssertEqual(Format.duration(ms: nil), "")
    }

    func testHashIsStandardFNV() {
        XCTAssertEqual(Format.fnv1a64Hex(""), "cbf29ce484222325")
        XCTAssertEqual(Format.fnv1a64Hex("a"), "af63dc4c8601ec8c")
    }

    func testCacheRoundTripKeepsTokensOut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = LibraryCache(folder: folder)
        XCTAssertNil(cache.loadLibrary())

        let library = MusicLibrary(tracks: sample, playlists: [Playlist(key: "p", title: "Mix", tracks: sample)],
                                   fetchedAt: Date(timeIntervalSince1970: 1_000))
        try cache.saveLibrary(library)
        let loaded = try XCTUnwrap(cache.loadLibrary())
        XCTAssertEqual(loaded.tracks, library.tracks)
        XCTAssertEqual(loaded.playlists, library.playlists)

        let server = PlexServer(name: "Home", uri: "https://x.example.invalid", machine: "m", remote: true, token: "fake-secret-token")
        try cache.saveServer(server)
        let text = try String(contentsOf: folder.appendingPathComponent("server.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("fake-secret-token"))
        let back = try XCTUnwrap(cache.loadServer())
        XCTAssertEqual(back.uri, server.uri)
        XCTAssertEqual(back.token, "")

        cache.clear()
        XCTAssertNil(cache.loadLibrary())
        XCTAssertNil(cache.loadServer())
    }
}
