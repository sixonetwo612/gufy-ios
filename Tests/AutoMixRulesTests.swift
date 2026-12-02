import XCTest
@testable import GufyPlayer

final class AutoMixRulesTests: XCTestCase {
    private func song(_ key: String, album: String = "a", number: Int? = 1, disc: Int? = 1,
                      ms: Int? = 200_000) -> Track {
        return Track(key: key, title: "t", albumKey: album, number: number, disc: disc, durationMs: ms)
    }

    private func reason(_ out: Track, _ incoming: Track, repeatOne: Bool = false,
                        gapless: Bool = false, enabled: Bool = true) -> String? {
        return AutoMixRules.skipReason(out: out, incoming: incoming, repeatOne: repeatOne,
                                       gapless: gapless, enabled: enabled)
    }

    func testPlainPairMayBlend() {
        XCTAssertNil(reason(song("1"), song("2")))
    }

    func testSameSong() {
        XCTAssertEqual(reason(song("1"), song("1")), "same song")
    }

    func testRepeatOne() {
        XCTAssertEqual(reason(song("1"), song("2"), repeatOne: true), "repeat one")
    }

    func testShortSongs() {
        XCTAssertEqual(reason(song("1", ms: 7_999), song("2")), "short")
        XCTAssertEqual(reason(song("1"), song("2", ms: 5_000)), "short")
        XCTAssertNil(reason(song("1", ms: 8_000), song("2", ms: 8_000)))
    }

    func testAlbumNeighboursOnlyWhenGapless() {
        let first = song("1", album: "x", number: 3)
        let second = song("2", album: "x", number: 4)
        XCTAssertEqual(reason(first, second, gapless: true), "album")
        XCTAssertNil(reason(first, second, gapless: false))
        // Not neighbours: track 3 then 5, another disc, another album, or backwards.
        XCTAssertNil(reason(first, song("3", album: "x", number: 5), gapless: true))
        XCTAssertNil(reason(first, song("4", album: "x", number: 4, disc: 2), gapless: true))
        XCTAssertNil(reason(first, song("5", album: "y", number: 4), gapless: true))
        XCTAssertNil(reason(second, first, gapless: true))
    }

    func testOff() {
        XCTAssertEqual(reason(song("1"), song("2"), enabled: false), "off")
    }

    func testEarliest() {
        XCTAssertEqual(AutoMixRules.earliest(position: 100, outgoingDuration: 300), 145)
        XCTAssertEqual(AutoMixRules.earliest(position: 100, outgoingDuration: 180), 112)
        // Exactly 90 s left still counts as plenty.
        XCTAssertEqual(AutoMixRules.earliest(position: 100, outgoingDuration: 190), 145)
        XCTAssertEqual(AutoMixRules.earliest(position: 0, outgoingDuration: 60), 12)
    }

    func testInWindow() {
        XCTAssertTrue(AutoMixRules.inWindow(position: 150, duration: 300))
        XCTAssertFalse(AutoMixRules.inWindow(position: 149.9, duration: 300))
        XCTAssertTrue(AutoMixRules.inWindow(position: 0, duration: 100))
    }
}
