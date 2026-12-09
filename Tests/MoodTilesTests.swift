import XCTest
@testable import GufyPlayer

// Batch 8: tests for MoodTiles (filled by the local worker from the examples in its doc comments).
final class MoodTilesTests: XCTestCase {
    func testExample1() {
        let result = MoodTiles.tiles(moods: [.chill, .happy, .chill])
        XCTAssertEqual(result, [
            MoodTile(mood: .happy, count: 1),
            MoodTile(mood: .chill, count: 2)
        ])
    }

    func testExample2() {
        let result = MoodTiles.tiles(moods: [])
        XCTAssertEqual(result, [])
    }

    func testExample3() {
        let result = MoodTiles.tiles(moods: [.dark, .dark, .calm], minCount: 2)
        XCTAssertEqual(result, [
            MoodTile(mood: .dark, count: 2)
        ])
    }
}
