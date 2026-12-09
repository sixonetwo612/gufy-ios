import XCTest
@testable import GufyPlayer

// Batch 8: tests for OfflineKeepPlan (filled by the local worker from the examples in its doc comments).
final class OfflineKeepPlanTests: XCTestCase {
    // liked ["a","b"], recent ["c","d","c","e"], keepRecent 2, auto true -> {"a","b","c","d"}
    func testWantedKeepRecentTwo() {
        let result = OfflineKeepPlan.wanted(liked: ["a", "b"], recent: ["c", "d", "c", "e"], keepRecent: 2, autoFavourites: true)
        XCTAssertEqual(result, ["a", "b", "c", "d"] as Set<String>)
    }

    // same, keepRecent 3 -> {"a","b","c","d","e"}
    func testWantedKeepRecentThree() {
        let result = OfflineKeepPlan.wanted(liked: ["a", "b"], recent: ["c", "d", "c", "e"], keepRecent: 3, autoFavourites: true)
        XCTAssertEqual(result, ["a", "b", "c", "d", "e"] as Set<String>)
    }

    // same, keepRecent 0, auto false -> {}
    func testWantedNothing() {
        let result = OfflineKeepPlan.wanted(liked: ["a", "b"], recent: ["c", "d", "c", "e"], keepRecent: 0, autoFavourites: false)
        XCTAssertEqual(result, Set<String>())
    }

    // liked ["a"], recent ["a","f"], keepRecent 1, auto false -> {"a"}
    func testWantedRecentOverlapsLiked() {
        let result = OfflineKeepPlan.wanted(liked: ["a"], recent: ["a", "f"], keepRecent: 1, autoFavourites: false)
        XCTAssertEqual(result, ["a"] as Set<String>)
    }

    // auto {"a","b","c"}, wanted {"b","z"} -> {"a","c"}
    func testToRemove() {
        let result = OfflineKeepPlan.toRemove(autoDownloaded: ["a", "b", "c"] as Set<String>, wanted: ["b", "z"] as Set<String>)
        XCTAssertEqual(result, ["a", "c"] as Set<String>)
    }

    // wanted {"a","b"}, onPhone {"b"} -> {"a"}
    func testToFetch() {
        let result = OfflineKeepPlan.toFetch(wanted: ["a", "b"] as Set<String>, onPhone: ["b"] as Set<String>)
        XCTAssertEqual(result, ["a"] as Set<String>)
    }
}
