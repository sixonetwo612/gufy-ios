import XCTest
@testable import GufyPlayer

// Batch 9a (B3): the small pure helpers of the tracker store.
final class TrackerStoreTests: XCTestCase {
    func testHTMLIsNotCSV() {
        XCTAssertTrue(TrackerHelp.looksLikeHTML(Data("<!DOCTYPE html><html>".utf8)))
        XCTAssertTrue(TrackerHelp.looksLikeHTML(Data("  <HTML lang=en>".utf8)))
        XCTAssertTrue(TrackerHelp.looksLikeHTML(Data()))
        XCTAssertFalse(TrackerHelp.looksLikeHTML(Data("Era,Name,Notes\n530,Grind,x\n".utf8)))
    }

    func testRefreshIsDueAfterTheWait() {
        XCTAssertTrue(TrackerHelp.isDue(last: 0, now: 1000, every: 100))
        XCTAssertFalse(TrackerHelp.isDue(last: 950, now: 1000, every: 100))
        XCTAssertTrue(TrackerHelp.isDue(last: 900, now: 1000, every: 100))
        // A clock that moved back counts as due.
        XCTAssertTrue(TrackerHelp.isDue(last: 2000, now: 1000, every: 100))
    }

    func testBackgroundRefreshOnlyOnWiFiWithoutLowData() {
        XCTAssertTrue(TrackerHelp.mayRefresh(NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)))
        XCTAssertFalse(TrackerHelp.mayRefresh(NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)))
        XCTAssertFalse(TrackerHelp.mayRefresh(NetworkState(isOnline: true, isExpensive: false, isConstrained: true, onWiFi: true)))
        XCTAssertFalse(TrackerHelp.mayRefresh(NetworkState(isOnline: false, isExpensive: false, isConstrained: false, onWiFi: true)))
    }

    func testNewsIsGroupedByDayNewestFirst() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func item(_ at: Double, _ title: String) -> TrackerNewsItem {
            TrackerNewsItem(at: at, kind: .newSong, era: "E", title: title, detail: "")
        }
        // 1000 and 2000 are on 1 Jan 1970; 100000 is on 2 Jan 1970.
        let groups = TrackerHelp.newsByDay([item(1000, "a"), item(100_000, "c"), item(2000, "b")], calendar: utc)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].items.map(\.title), ["c"])
        XCTAssertEqual(groups[1].items.map(\.title), ["b", "a"])
        XCTAssertTrue(groups[0].day > groups[1].day)
        XCTAssertTrue(TrackerHelp.newsByDay([], calendar: utc).isEmpty)
    }

    func testFileNamesKeepOnlySafeCharacters() {
        XCTAssertEqual(TrackerDisk.clean("1FUz-AQ_x"), "1FUz-AQ_x")
        XCTAssertEqual(TrackerDisk.clean("../a b/c"), "abc")
    }

    func testStoreKeyJoinsSheetAndTab() {
        XCTAssertEqual(TrackerHelp.key("abc", "12"), "abc|12")
    }
}
