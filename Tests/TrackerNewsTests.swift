import XCTest
@testable import GufyPlayer

// Batch 9a, B2: pins TrackerNews (desktop tracker_news.rs). Skipped until B2 builds it.
final class TrackerNewsTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B2") }

    // A song as TrackerParse would give it: displayTitle = first line, cells = Era + Name + the given ones.
    private func song(_ title: String, era: String = "A", _ extra: [(String, String)] = [],
                      kind: String? = nil, leakDate: String? = nil) -> TrackerSong {
        let first = title.components(separatedBy: "\n")[0]
        let cells = [TrackerCell(heading: "Era", value: era), TrackerCell(heading: "Name", value: first)]
            + extra.map { TrackerCell(heading: $0.0, value: $0.1) }
        return TrackerSong(title: title, displayTitle: first, emoji: nil, length: nil, leakDate: leakDate, kind: kind,
                           tags: [], notes: "", link: nil, playableLink: nil, row: 0, cells: cells)
    }

    private func era(_ name: String, _ songs: [TrackerSong]) -> TrackerEra {
        TrackerEra(name: name, subtitle: "", names: [], story: "", timeline: "", counts: "", songs: songs)
    }

    private func item(_ kind: TrackerNewsKind, _ era: String, _ title: String, _ detail: String) -> TrackerNewsItem {
        TrackerNewsItem(at: 100, kind: kind, era: era, title: title, detail: detail)
    }

    func testSongKey() {
        XCTAssertEqual(TrackerNews.songKey(era: " Lyfe ", title: "Grind\n(prod. X)"), "lyfe\u{1f}grind")
        XCTAssertEqual(TrackerNews.songKey(era: "ÉRA", title: "Café "), "era\u{1f}cafe")
    }

    func testTelling() {
        XCTAssertTrue(TrackerNews.telling("Quality"))
        XCTAssertTrue(TrackerNews.telling("Leak Date"))
        for quiet in ["Link(s)", "LINKS", "Era", "Rec. Era", "Rel. Era", "Name", " name "] {
            XCTAssertFalse(TrackerNews.telling(quiet), quiet)
        }
    }

    func testShort() {
        let ninety = String(repeating: "a", count: 90)
        XCTAssertEqual(TrackerNews.short(ninety), ninety)
        XCTAssertEqual(TrackerNews.short(ninety + "b"), ninety + "...")
        XCTAssertEqual(TrackerNews.short(String(repeating: "é", count: 91)), String(repeating: "é", count: 90) + "...")
    }

    func testAbout() {
        let full = song("x", [("Quality", "CD Quality")], kind: "OG File", leakDate: "Sep 9, 2024")
        XCTAssertEqual(TrackerNews.about(full), "OG File · CD Quality · Sep 9, 2024")
        XCTAssertEqual(TrackerNews.about(song("x", [("Quality", "Lossless")])), "Lossless")
        XCTAssertEqual(TrackerNews.about(song("x")), "")
    }

    func testSameCellsIgnoresLinksAndOrder() {
        let a = song("x", [("Quality", "CDQ"), ("Notes", "n"), ("Link(s)", "https://a")])
        let b = song("x", [("Notes", "n"), ("QUALITY", "CDQ"), ("Link(s)", "https://b")])
        XCTAssertTrue(TrackerNews.sameCells(a, b))
        XCTAssertFalse(TrackerNews.sameCells(a, song("x", [("Quality", "LQ"), ("Notes", "n")])))
    }

    func testChanges() {
        let before = song("x", [("Quality", "Snippet"), ("Leak Date", "Jan 1"), ("Link(s)", "https://a")])
        let now = song("x", [("Quality", "CD Quality"), ("Notes", "new note"), ("Link(s)", "https://b")])
        XCTAssertEqual(TrackerNews.changes(before: before, now: now),
                       ["Quality: CD Quality", "Notes: new note", "Leak Date: cleared"])
        let long = String(repeating: "z", count: 100)
        XCTAssertEqual(TrackerNews.changes(before: song("x"), now: song("x", [("Notes", long)])),
                       ["Notes: " + String(repeating: "z", count: 90) + "..."])
    }

    func testNothingChanged() {
        let eras = [era("A", [song("x", [("Quality", "CDQ")]), song("y")])]
        XCTAssertEqual(TrackerNews.diff(old: eras, new: eras, at: 100), [])
    }

    func testLinkOnlyChangeIsQuiet() {
        let old = [era("A", [song("x", [("Link(s)", "https://a")])])]
        let new = [era("A", [song("x", [("Link(s)", "https://b")])])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [])
    }

    func testNewEra() {
        let old = [era("A", [song("x")])]
        let one = [era("A", [song("x")]), era("B", [song("y", era: "B")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: one, at: 100), [item(.newEra, "B", "B", "1 song")])
        let two = [era("A", [song("x")]), era("B", [song("y", era: "B"), song("z", era: "B")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: two, at: 100), [item(.newEra, "B", "B", "2 songs")])
    }

    func testNewSong() {
        let old = [era("A", [song("x")])]
        let new = [era("A", [song("x"), song("y\n(prod. Z)", kind: "OG File")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [item(.newSong, "A", "y", "OG File")])
    }

    func testChanged() {
        let old = [era("A", [song("x", [("Quality", "Snippet")])])]
        let new = [era("A", [song("x", [("Quality", "CD Quality")])])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [item(.changed, "A", "x", "Quality: CD Quality")])
    }

    func testGone() {
        let old = [era("A", [song("x"), song("y")])]
        let new = [era("A", [song("x")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [item(.gone, "A", "y", "")])
    }

    func testEraTakenOffIsQuiet() {
        let old = [era("A", [song("x")]), era("B", [song("y", era: "B")])]
        let new = [era("A", [song("x")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [])
    }

    func testRenamedSongIsNewAndGone() {
        let old = [era("A", [song("x")])]
        let new = [era("A", [song("x2")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100),
                       [item(.newSong, "A", "x2", ""), item(.gone, "A", "x", "")])
    }

    func testSameTitleTwicePairsTheMovedOnes() {
        let old = [era("A", [song("x", [("Quality", "a")]), song("x", [("Quality", "b")])])]
        let new = [era("A", [song("x", [("Quality", "b")]), song("x", [("Quality", "c")])])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [item(.changed, "A", "x", "Quality: c")])
    }

    func testEraAndTitleMatchIgnoreCase() {
        let old = [era("Lyfe", [song("Woah", era: "Lyfe")])]
        let new = [era("LYFE", [song("WOAH", era: "LYFE")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [])
    }

    func testSortedByKindKeepingOrder() {
        let old = [era("A", [song("x"), song("y"), song("z", [("Quality", "q1")]), song("u")])]
        let new = [era("A", [song("w"), song("x"), song("z", [("Quality", "q2")]), song("v")]),
                   era("B", [song("b", era: "B")])]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100), [
            item(.newEra, "B", "B", "1 song"),
            item(.newSong, "A", "w", ""),
            item(.newSong, "A", "v", ""),
            item(.changed, "A", "z", "Quality: q2"),
            item(.gone, "A", "y", ""),
            item(.gone, "A", "u", ""),
        ])
    }

    func testLaidOutAgain() {
        let old = [era("A", (0...150).map { song("s\($0)") })]
        let new = [era("A", (0...150).map { song("t\($0)") })]
        XCTAssertEqual(TrackerNews.diff(old: old, new: new, at: 100),
                       [item(.changed, "", "The sheet was laid out again", "302 changes at once, too many to list")])
    }

    func testExactlyThreeHundredIsListed() {
        let old = [era("A", [song("x")])]
        let new = [era("A", [song("x")] + (1...300).map { song("n\($0)") })]
        let found = TrackerNews.diff(old: old, new: new, at: 100)
        XCTAssertEqual(found.count, 300)
        XCTAssertEqual(found.first, item(.newSong, "A", "n1", ""))
    }

    func testMergedKeepsNewest() {
        let old = (0..<499).map { TrackerNewsItem(at: Double($0), kind: .newSong, era: "A", title: "o\($0)", detail: "") }
        let feed = TrackerNewsFeed(items: old, seenAt: 42)
        let added = (0..<3).map { TrackerNewsItem(at: 1000, kind: .gone, era: "A", title: "n\($0)", detail: "") }
        let merged = TrackerNews.merged(feed, adding: added)
        XCTAssertEqual(merged.items.count, 500)
        XCTAssertEqual(merged.items.first?.title, "o2")
        XCTAssertEqual(merged.items.last?.title, "n2")
        XCTAssertEqual(merged.seenAt, 42)
        XCTAssertEqual(TrackerNews.merged(TrackerNewsFeed(), adding: added).items, added)
    }
}
