import XCTest
@testable import GufyPlayer

// The made-up library of the speed measurements must be the same every time and the right size.
final class SpeedLibraryTests: XCTestCase {
    func testSizeSameTwiceAndUniqueKeys() {
        let library = SpeedLibrary.make()
        let again = SpeedLibrary.make()
        XCTAssertEqual(library.tracks, again.tracks)
        XCTAssertEqual(library.playlists, again.playlists)
        XCTAssertEqual(library.fetchedAt, again.fetchedAt)

        let index = LibraryIndex(library: library)
        XCTAssertEqual(index.albums.count, 5000)
        XCTAssertEqual(index.tracks.count, 50_000)
        XCTAssertEqual(Set(index.tracks.map { $0.key }).count, 50_000)
        XCTAssertEqual(index.playlists.count, 20)
    }
}
