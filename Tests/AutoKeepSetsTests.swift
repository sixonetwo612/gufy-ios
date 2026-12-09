import XCTest
@testable import GufyPlayer

final class AutoKeepSetsTests: XCTestCase {
    private func group(_ keys: [String]) -> DownloadGroup {
        return DownloadGroup(kind: .album, key: "x", title: "T", subtitle: "", thumb: nil, trackKeys: keys,
                             addedAt: Date(timeIntervalSince1970: 1))
    }

    func testAutoOnlyDropsSongsOfRequestedGroups() {
        XCTAssertEqual(AutoKeepSets.autoOnly(auto: ["a", "b"], groups: [group(["b", "c"])]), ["a"])
    }

    func testAutoOnlyWithoutGroupsKeepsAll() {
        XCTAssertEqual(AutoKeepSets.autoOnly(auto: ["a", "b"], groups: []), ["a", "b"])
    }

    func testRemovableNeedsUnwantedAndNotRequested() {
        let result = AutoKeepSets.removable(auto: ["a", "b", "c"], wanted: ["b"], groups: [group(["c"])])
        XCTAssertEqual(result, ["a"])
    }

    func testRemovableAllWhenNothingWanted() {
        XCTAssertEqual(AutoKeepSets.removable(auto: ["a", "b"], wanted: [], groups: []), ["a", "b"])
    }

    func testRecentKeysNewestFirstSkipsNeverPlayed() {
        let result = AutoKeepSets.recentKeys(lastPlayed: ["a": 5, "b": 9, "c": 0, "d": 5])
        XCTAssertEqual(result, ["b", "a", "d"])
    }
}
