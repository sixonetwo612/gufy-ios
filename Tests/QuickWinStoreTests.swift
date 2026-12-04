import XCTest
@testable import GufyPlayer

final class QuickWinStoreTests: XCTestCase {
    func testPinPutsNewestFirst() {
        var pins = PinnedHome()
        pins.pin(.album, "a1")
        pins.pin(.artist, "Nova")
        pins.pin(.playlist, "p9")
        XCTAssertEqual(pins.items.map { $0.itemID }, ["p9", "Nova", "a1"])
    }

    func testPinningAgainMovesToTopWithoutRepeat() {
        var pins = PinnedHome()
        pins.pin(.album, "a1")
        pins.pin(.album, "a2")
        pins.pin(.album, "a1")
        XCTAssertEqual(pins.items.map { $0.itemID }, ["a1", "a2"])
    }

    func testSameIdInDifferentKindsIsNotARepeat() {
        var pins = PinnedHome()
        pins.pin(.album, "x")
        pins.pin(.artist, "x")
        XCTAssertEqual(pins.items.count, 2)
        XCTAssertTrue(pins.contains(.album, "x"))
        XCTAssertTrue(pins.contains(.artist, "x"))
    }

    func testPinsAreCappedAtTwelveKeepingNewest() {
        var pins = PinnedHome()
        for number in 1...15 { pins.pin(.album, "a\(number)") }
        XCTAssertEqual(pins.items.count, 12)
        XCTAssertEqual(pins.items.first?.itemID, "a15")
        XCTAssertEqual(pins.items.last?.itemID, "a4")
    }

    func testUnpinRemovesOnlyThatOne() {
        var pins = PinnedHome()
        pins.pin(.album, "a1")
        pins.pin(.playlist, "a1")
        pins.unpin(.album, "a1")
        XCTAssertFalse(pins.contains(.album, "a1"))
        XCTAssertTrue(pins.contains(.playlist, "a1"))
    }

    func testPinsSurviveSavingAndLoading() {
        var pins = PinnedHome()
        pins.pin(.artist, "Nova")
        pins.pin(.album, "a1")
        let back = PinnedHome.decode(pins.encoded())
        XCTAssertEqual(back, pins)
        XCTAssertEqual(PinnedHome.decode(nil).items.count, 0)
        XCTAssertEqual(PinnedHome.decode(Data("junk".utf8)).items.count, 0)
    }

    func testRecentSearchesNewestFirstAndCapped() {
        var recent = RecentSearches()
        for number in 1...12 { recent.add("song \(number)") }
        XCTAssertEqual(recent.items.count, 10)
        XCTAssertEqual(recent.items.first, "song 12")
        XCTAssertEqual(recent.items.last, "song 3")
    }

    func testRecentSearchRepeatIgnoresCaseAndMovesToTop() {
        var recent = RecentSearches()
        recent.add("blue")
        recent.add("red")
        recent.add("BLUE")
        XCTAssertEqual(recent.items, ["BLUE", "red"])
    }

    func testRecentSearchIgnoresBlankAndTrims() {
        var recent = RecentSearches()
        recent.add("   ")
        recent.add("")
        recent.add("  green  ")
        XCTAssertEqual(recent.items, ["green"])
    }

    func testRecentSearchRemoveClearAndSaveLoad() {
        var recent = RecentSearches()
        recent.add("one")
        recent.add("two")
        recent.remove("ONE")
        XCTAssertEqual(recent.items, ["two"])
        XCTAssertEqual(RecentSearches.decode(recent.encoded()), recent)
        recent.clear()
        XCTAssertTrue(recent.items.isEmpty)
        XCTAssertTrue(RecentSearches.decode(Data("junk".utf8)).items.isEmpty)
    }
}
