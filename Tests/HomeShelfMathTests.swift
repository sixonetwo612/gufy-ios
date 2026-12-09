import XCTest
@testable import GufyPlayer

// Batch 8: tests for HomeShelfMath (filled by the local worker from the examples in its doc comments).
final class HomeShelfMathTests: XCTestCase {
    // isUnreleasedEra examples
    func testIsUnreleasedEraStarMidnights() {
        XCTAssertTrue(HomeShelfMath.isUnreleasedEra("*Midnights"))
    }

    func testIsUnreleasedEraTwoSpacesStarLover() {
        XCTAssertTrue(HomeShelfMath.isUnreleasedEra("  *Lover"))
    }

    func testIsUnreleasedEraPlainMidnights() {
        XCTAssertFalse(HomeShelfMath.isUnreleasedEra("Midnights"))
    }

    func testIsUnreleasedEraBareStar() {
        XCTAssertFalse(HomeShelfMath.isUnreleasedEra("*"))
    }

    func testIsUnreleasedEraStarAndSpace() {
        XCTAssertFalse(HomeShelfMath.isUnreleasedEra("* "))
    }

    func testIsUnreleasedEraStarAtEnd() {
        XCTAssertFalse(HomeShelfMath.isUnreleasedEra("Lover*"))
    }

    func testIsUnreleasedEraEmptyString() {
        XCTAssertFalse(HomeShelfMath.isUnreleasedEra(""))
    }

    // eraName examples
    func testEraNameStarMidnights() {
        XCTAssertEqual(HomeShelfMath.eraName("*Midnights"), "Midnights")
    }

    func testEraNameSpacesStarLoverSpaces() {
        XCTAssertEqual(HomeShelfMath.eraName(" * Lover "), "Lover")
    }

    func testEraNamePlainRed() {
        XCTAssertEqual(HomeShelfMath.eraName("Red"), "Red")
    }

    // albumsNotFinished examples (minShare 0.25)
    func testAlbumsNotFinishedHalfPlayed() {
        // played ["a": {"1","2"}], counts ["a": 4] -> ["a"]
        let result = HomeShelfMath.albumsNotFinished(played: ["a": ["1", "2"]], trackCounts: ["a": 4])
        XCTAssertEqual(result, ["a"])
    }

    func testAlbumsNotFinishedShareTooLow() {
        // played ["b": {"1"}], counts ["b": 10] -> []
        let result = HomeShelfMath.albumsNotFinished(played: ["b": ["1"]], trackCounts: ["b": 10])
        XCTAssertEqual(result, [])
    }

    func testAlbumsNotFinishedAlreadyFinished() {
        // played ["c": {"1","2"}], counts ["c": 2] -> []
        let result = HomeShelfMath.albumsNotFinished(played: ["c": ["1", "2"]], trackCounts: ["c": 2])
        XCTAssertEqual(result, [])
    }

    func testAlbumsNotFinishedBadDataShareOverOne() {
        // played ["d": {"1","2","3"}], counts ["d": 2] -> []
        let result = HomeShelfMath.albumsNotFinished(played: ["d": ["1", "2", "3"]], trackCounts: ["d": 2])
        XCTAssertEqual(result, [])
    }

    func testAlbumsNotFinishedUnknownCount() {
        // played ["e": {"1"}], counts [:] -> []
        let result = HomeShelfMath.albumsNotFinished(played: ["e": ["1"]], trackCounts: [:])
        XCTAssertEqual(result, [])
    }

    func testAlbumsNotFinishedTieByKeyAscending() {
        // played ["x": {"1"}, "y": {"1","2","3"}, "z": {"1"}], counts all 4 -> ["y", "x", "z"]
        let result = HomeShelfMath.albumsNotFinished(
            played: ["x": ["1"], "y": ["1", "2", "3"], "z": ["1"]],
            trackCounts: ["x": 4, "y": 4, "z": 4])
        XCTAssertEqual(result, ["y", "x", "z"])
    }

    func testAlbumsNotFinishedLimitTwo() {
        // same with limit 2 -> ["y", "x"]
        let result = HomeShelfMath.albumsNotFinished(
            played: ["x": ["1"], "y": ["1", "2", "3"], "z": ["1"]],
            trackCounts: ["x": 4, "y": 4, "z": 4], limit: 2)
        XCTAssertEqual(result, ["y", "x"])
    }
}
