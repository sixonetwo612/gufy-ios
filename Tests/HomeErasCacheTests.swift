import XCTest
@testable import GufyPlayer

// HomeErasCache gives what SkinModelFactory.homeEras gives, and makes it again only when something changed.
@MainActor
final class HomeErasCacheTests: XCTestCase {
    private let index = LibraryIndex(library: MusicLibrary(tracks: [
        HomeErasCacheTests.track("1", albumKey: "a", year: 2020),
        HomeErasCacheTests.track("2", albumKey: "b", year: 2024),
        HomeErasCacheTests.track("3", albumKey: "c", year: 2022),
    ], playlists: [], fetchedAt: Date(timeIntervalSince1970: 0)))

    private nonisolated static func track(_ key: String, albumKey: String, year: Int) -> Track {
        Track(key: key, title: "Song \(key)", artist: "A", trackArtist: "", album: "Album \(albumKey)",
              albumKey: albumKey, number: nil, durationMs: nil, container: "", codec: "",
              bitDepth: nil, samplingRate: nil, thumb: "/t/\(key)", year: year)
    }

    private func get(_ cache: HomeErasCache, index: LibraryIndex? = nil, revision: Int = 1,
                     playing: String? = nil, artOn: Bool = true) -> (eras: [HomeEra], erasID: UUID, artistName: String) {
        cache.eras(index: index ?? self.index, artRevision: revision, playingAlbumID: playing,
                   artOn: artOn) { _ in nil }
    }

    private func lines(_ eras: [HomeEra]) -> [String] {
        eras.map { "\($0.id) \($0.era.title) \($0.songCount) \($0.year ?? 0) \($0.isPlaying)" }
    }

    func testSameErasAsHomeEras() {
        let cache = HomeErasCache()
        let cases: [String?] = [nil, "c", "unknown", nil]
        for playing in cases {
            let want = SkinModelFactory.homeEras(albums: index.albums, playingAlbumID: playing, artOn: true) { _ in nil }
            let got = get(cache, playing: playing)
            XCTAssertEqual(lines(got.eras), lines(want), playing ?? "nothing")
            XCTAssertEqual(got.eras.map { $0.era }, want.map { $0.era })
            XCTAssertEqual(got.artistName, "A")
        }
    }

    func testSameIDWhileNothingChanges() {
        let cache = HomeErasCache()
        XCTAssertEqual(get(cache, playing: "a").erasID, get(cache, playing: "a").erasID)
    }

    func testNewIDWhenSomethingChanges() {
        let cache = HomeErasCache()
        var last = get(cache).erasID
        // each step changes one thing from the step before
        let other = LibraryIndex(library: index.library)
        for next in [get(cache, index: other).erasID,
                     get(cache, index: other, revision: 2).erasID,
                     get(cache, index: other, revision: 2, artOn: false).erasID,
                     get(cache, index: other, revision: 2, playing: "a", artOn: false).erasID] {
            XCTAssertNotEqual(next, last)
            last = next
        }
    }
}
