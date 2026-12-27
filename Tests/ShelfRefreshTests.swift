import XCTest
@testable import GufyPlayer

// The decisions behind the AR shelf: when it listens to camera frames, and which pictures it fetches.
final class ShelfRefreshTests: XCTestCase {
    func testOnlyTheFirstFramePlacesTheShelf() {
        var placement = ShelfPlacement()
        XCTAssertTrue(placement.wantsFrames)
        XCTAssertTrue(placement.frameArrived())
        XCTAssertFalse(placement.wantsFrames)
        XCTAssertFalse(placement.frameArrived())
    }

    func testLateArtIsFetchedOnce() {
        // The cover is shown; the pendant arrives later.
        let shown: [ShelfArt.Piece: String] = [.cover: "c1"]
        XCTAssertEqual(ShelfArt.toLoad(wanted: [.cover: "c1"], shown: shown, loading: [:]), [])
        XCTAssertEqual(ShelfArt.toLoad(wanted: [.cover: "c1", .pendant: "p1"], shown: shown, loading: [:]), [.pendant])
        XCTAssertEqual(ShelfArt.toLoad(wanted: [.cover: "c1", .pendant: "p1"], shown: shown, loading: [.pendant: "p1"]), [])
    }

    func testAChangedPictureIsFetchedAgain() {
        XCTAssertEqual(ShelfArt.toLoad(wanted: [.cover: "c2", .logo: "l1"], shown: [.cover: "c1"], loading: [:]),
                       [.cover, .logo])
    }
}
