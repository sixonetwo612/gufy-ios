import XCTest
@testable import GufyPlayer

// Picking lyric lines for a share card, and the safe file names.
final class LyricPickTests: XCTestCase {
    private let lines = [
        LyricLine(time: 1, text: "one"), LyricLine(time: 2, text: ""), LyricLine(time: 3, text: "three"),
        LyricLine(time: 4, text: "four"), LyricLine(time: 5, text: "five"), LyricLine(time: 6, text: "six"),
        LyricLine(time: 7, text: "seven"), LyricLine(time: 8, text: "  "),
    ]

    func testToggleOnAndOff() {
        var pick = LyricPick()
        XCTAssertTrue(pick.toggle(2, in: lines))
        XCTAssertTrue(pick.isPicked(2))
        XCTAssertTrue(pick.toggle(2, in: lines))
        XCTAssertFalse(pick.isPicked(2))
    }

    func testBlankAndMissingLinesAreSkipped() {
        var pick = LyricPick()
        XCTAssertFalse(pick.toggle(1, in: lines))
        XCTAssertFalse(pick.toggle(7, in: lines))
        XCTAssertFalse(pick.toggle(99, in: lines))
        XCTAssertFalse(pick.toggle(-1, in: lines))
        XCTAssertTrue(pick.picked.isEmpty)
    }

    func testLimitOfFive() {
        var pick = LyricPick()
        for index in [0, 2, 3, 4, 5] { XCTAssertTrue(pick.toggle(index, in: lines)) }
        XCTAssertTrue(pick.isFull)
        XCTAssertFalse(pick.toggle(6, in: lines))
        XCTAssertEqual(pick.picked.count, 5)
        // Un-picking still works when full, and frees a place.
        XCTAssertTrue(pick.toggle(0, in: lines))
        XCTAssertTrue(pick.toggle(6, in: lines))
    }

    func testTextsAreInSongOrder() {
        var pick = LyricPick()
        pick.toggle(6, in: lines)
        pick.toggle(0, in: lines)
        pick.toggle(3, in: lines)
        XCTAssertEqual(pick.texts(in: lines), ["one", "four", "seven"])
    }

    func testPreselectedLine() {
        XCTAssertEqual(LyricPick(lines: lines, current: 3).picked, [3])
        XCTAssertTrue(LyricPick(lines: lines, current: nil).picked.isEmpty)
        XCTAssertTrue(LyricPick(lines: lines, current: 1).picked.isEmpty)   // blank line
        XCTAssertTrue(LyricPick(lines: lines, current: 50).picked.isEmpty)
    }

    func testUntimedLyricsWork() {
        let plain = [LyricLine(time: nil, text: "la"), LyricLine(time: nil, text: "li")]
        var pick = LyricPick(lines: plain, current: nil)
        XCTAssertTrue(pick.toggle(1, in: plain))
        XCTAssertEqual(pick.texts(in: plain), ["li"])
    }

    // MARK: file names

    func testNormalName() {
        XCTAssertEqual(ShareFileName.make(title: "Gold Fronts", artist: "Some Artist"), "Gold Fronts - Some Artist")
    }

    func testEmptyTitleAndArtist() {
        XCTAssertEqual(ShareFileName.make(title: "", artist: ""), "Gufy song")
        XCTAssertEqual(ShareFileName.make(title: "   ", artist: "Band"), "Band")
        XCTAssertEqual(ShareFileName.make(title: "Song", artist: ""), "Song")
    }

    func testEmojiAndSlashesAreRemoved() {
        XCTAssertEqual(ShareFileName.make(title: "Fire 🔥 Song", artist: "AC/DC"), "Fire Song - AC DC")
        XCTAssertEqual(ShareFileName.make(title: "../../etc/passwd", artist: "x"), "etc passwd - x")
        XCTAssertEqual(ShareFileName.make(title: "🔥🔥", artist: "🎵"), "Gufy song")
    }

    func testVeryLongNamesAreCut() {
        let long = String(repeating: "a", count: 500)
        let name = ShareFileName.make(title: long, artist: long)
        XCTAssertEqual(name.count, 40 + 3 + 40)
    }
}
