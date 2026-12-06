import XCTest
@testable import GufyPlayer

// The lyrics search index: adding, replacing, folding, the cap, the line pick and the disk copy.
final class LyricIndexTests: XCTestCase {
    func testAddAndFind() {
        var index = LyricIndex()
        index.set(trackKey: "1", lines: ["Hello there", "  Silver moon  ", ""])
        index.set(trackKey: "2", lines: ["Nothing to see"])
        XCTAssertEqual(index.search("silver"), [LyricHit(trackKey: "1", line: "Silver moon")])
        XCTAssertEqual(index.count, 2)
    }

    func testReplaceKeepsOnlyTheNewLines() {
        var index = LyricIndex()
        index.set(trackKey: "1", lines: ["old words here"])
        index.set(trackKey: "1", lines: ["fresh words here"])
        XCTAssertTrue(index.search("old words").isEmpty)
        XCTAssertEqual(index.search("fresh words").map { $0.trackKey }, ["1"])
        index.set(trackKey: "1", lines: [])
        XCTAssertEqual(index.count, 0)
    }

    func testSearchIgnoresCaseAndAccents() {
        var index = LyricIndex()
        index.set(trackKey: "1", lines: ["Caf\u{00E9} Nocturne tonight"])
        XCTAssertEqual(index.search("CAFE noct").count, 1)
        XCTAssertEqual(index.search("caf\u{00E9}").count, 1)
    }

    func testUnderThreeLettersFindsNothing() {
        var index = LyricIndex()
        index.set(trackKey: "1", lines: ["la la la"])
        XCTAssertTrue(index.search("la").isEmpty)
        XCTAssertTrue(index.search(" la ").isEmpty)
        XCTAssertEqual(index.search("la l").count, 1)
    }

    func testResultsAreCappedAtFifty() {
        var index = LyricIndex()
        for n in 0..<80 { index.set(trackKey: String(format: "%03d", n), lines: ["every song has the word lantern"]) }
        let hits = index.search("lantern")
        XCTAssertEqual(hits.count, 50)
        XCTAssertEqual(hits.first?.trackKey, "000")
        XCTAssertEqual(index.search("lantern", limit: 5).count, 5)
    }

    func testLinePickTakesTheFirstMatchingLine() {
        let lines = ["First line", "The harbor knew", "Harbor again"]
        XCTAssertEqual(LyricIndex.matchingLine(in: lines, needle: LyricIndex.needle("HARBOR")), "The harbor knew")
        XCTAssertNil(LyricIndex.matchingLine(in: lines, needle: LyricIndex.needle("zebra")))
        XCTAssertNil(LyricIndex.matchingLine(in: lines, needle: ""))
    }

    func testFakeIndexFindsTheBuiltInLyricsForEverySong() {
        let index = LyricIndex.fake(trackKeys: ["1", "2", "3"])
        XCTAssertEqual(index.search("harbor knew").count, 3)
        XCTAssertEqual(index.search("harbor knew").first?.line, "But the harbor knew your name")
    }

    // The store keeps the index up to date when lyrics are saved, and builds it from old files once.
    func testStoreKeepsTheIndexAndRebuildsIt() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lyric-index-\(UUID().uuidString)")
        let store = LyricsStore(folder: folder)
        let old = LyricsDocument(kind: .synced, text: "[00:01.00]Old song about rivers\n[00:05.00]Second line", source: "plex", savedAt: Date())
        store.save(old, trackKey: "7")                          // saved before any index exists

        let built = store.searchIndex(rebuildFor: ["7", "8"])
        XCTAssertEqual(built.search("rivers").map { $0.trackKey }, ["7"])

        store.save(LyricsDocument(kind: .plain, text: "New tune about oceans", source: "lrclib", savedAt: Date()), trackKey: "8")
        let later = store.searchIndex(rebuildFor: [])
        XCTAssertEqual(later.search("oceans").map { $0.trackKey }, ["8"])
        XCTAssertEqual(later.search("rivers").map { $0.trackKey }, ["7"])

        store.save(LyricsDocument(kind: .none, text: "", source: "plex", savedAt: Date()), trackKey: "7")
        XCTAssertTrue(store.searchIndex(rebuildFor: []).search("rivers").isEmpty)
    }
}
