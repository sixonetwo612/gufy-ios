import XCTest
@testable import GufyPlayer

// Batch 9a: pins TrackerParse's rules (written in the contract commit; B1 removes the skip and makes them pass
// without changing them). The sheet shape copies the real Yeat tracker export.
final class TrackerParseTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("until B1")
    }

    // Writes rows as CSV, quoting cells with commas, quotes or line breaks.
    private func csv(_ rows: [[String]]) -> String {
        rows.map { row in
            row.map { cell in
                cell.contains(",") || cell.contains("\"") || cell.contains("\n")
                    ? "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : cell
            }.joined(separator: ",")
        }.joined(separator: "\n") + "\n"
    }

    private let header = ["Era", "Name", "Notes\n(Join the Yeat Hub Discord!)", "Track Length", "File Date",
                          "First Preview", "Leak Date", "OG File Leak Date", "Type", "Available Length", "Quality", "Link(s)"]

    private var sheetRows: [[String]] {
        [
            header,
            ["6 Total Full\n3 Snippets", "530\n(Collaboration with YNGROY as 530)\n℗ 2017 YEAT",
             "(Late 2016) (begins)\n(2017) (signs)", "", "", "", "A long write-up about the era.", "", "", "", "", ""],
            ["530", "foreign", "OG Filename: foreign\nPreviewed on Reddit", "", "", "Leaked", "Apr 23, 2023", "N/A",
             "Throwaway", "Snippet", "High Quality", "https://pillows.su/f/fb07"],
            ["530", "Grind\n(prod. Chris Lucci)", "", "2:20", "Jul 16, 2017", "N/A", "Sep 9, 2024", "Aug 12, 2025",
             "OG File", "OG File", "CD Quality", "https://pillows.su/f/6c73/"],
            header,                                                       // a repeated header row is skipped
            ["Lyfe", "Name", "", "Track Length", "", "", "", "", "", "", "", ""], // "Name" / "Track Length" row skipped
            ["Lyfe", "   ", "", "", "", "", "", "", "", "", "", ""],      // empty title skipped
            ["", "No era", "", "", "", "", "", "", "", "", "", ""],       // no era name skipped
            ["Lyfe", "⭐ Big Dog - Woah (prod. X)", "", "", "", "", "", "", "", "Not Available", "", ""],
        ]
    }

    // MARK: columns

    func testColumnsFromStandardHeader() {
        XCTAssertEqual(TrackerParse.columns(fromHeader: header),
                       TrackerParse.Columns(era: 0, eraFallback: 0, name: 1, notes: 2, length: 3, date: 6, fileDate: 4,
                                            preview: 5, ogLeak: 7, kind: 8, available: 9, quality: 10, link: 11))
    }

    func testColumnsReleasedEraAndOtherNames() {
        let row = ["Rel. Era", "Rec. Era", "Song Name", "Notes", "Length", "Leak Date", "Type", "Quality", "Main Link"]
        XCTAssertEqual(TrackerParse.columns(fromHeader: row),
                       TrackerParse.Columns(era: 0, eraFallback: 1, name: 2, notes: 3, length: 4, date: 5, fileDate: nil,
                                            preview: nil, ogLeak: nil, kind: 6, available: nil, quality: 7, link: 8))
    }

    func testColumnsNeedEraAndName() {
        XCTAssertNil(TrackerParse.columns(fromHeader: ["530", "foreign", "notes"]))
        XCTAssertNil(TrackerParse.columns(fromHeader: ["Era", "Title"]))
    }

    // MARK: eras

    func testErasFromSheet() {
        let eras = TrackerParse.eras(from: CSVTable.parse(csv(sheetRows)))
        XCTAssertEqual(eras.map(\.name), ["530", "Lyfe"])

        let first = eras[0]
        XCTAssertEqual(first.names, ["(Collaboration with YNGROY as 530)", "℗ 2017 YEAT"])
        XCTAssertEqual(first.subtitle, "(Collaboration with YNGROY as 530), ℗ 2017 YEAT")
        XCTAssertEqual(first.story, "A long write-up about the era.")
        XCTAssertEqual(first.timeline, "(Late 2016) (begins) / (2017) (signs)")
        XCTAssertEqual(first.counts, "6 Total Full, 3 Snippets")
        XCTAssertEqual(first.songs.count, 2)

        let foreign = first.songs[0]
        XCTAssertEqual(foreign.title, "foreign")
        XCTAssertEqual(foreign.displayTitle, "foreign")
        XCTAssertNil(foreign.emoji)
        XCTAssertNil(foreign.length)
        XCTAssertEqual(foreign.leakDate, "Apr 23, 2023")
        XCTAssertEqual(foreign.kind, "Throwaway")
        XCTAssertEqual(foreign.tags, ["Throwaway", "Snippet", "High Quality"])
        XCTAssertEqual(foreign.notes, "OG Filename: foreign / Previewed on Reddit")
        XCTAssertEqual(foreign.link, "https://pillows.su/f/fb07")
        XCTAssertEqual(foreign.playableLink, "https://api.pillows.su/api/download/fb07")
        XCTAssertEqual(foreign.row, 0)
        XCTAssertEqual(foreign.cells, [
            TrackerCell(heading: "Era", value: "530"),
            TrackerCell(heading: "Name", value: "foreign"),
            TrackerCell(heading: "Notes", value: "OG Filename: foreign / Previewed on Reddit"),
            TrackerCell(heading: "First Preview", value: "Leaked"),
            TrackerCell(heading: "Leak Date", value: "Apr 23, 2023"),
            TrackerCell(heading: "Type", value: "Throwaway"),
            TrackerCell(heading: "Available Length", value: "Snippet"),
            TrackerCell(heading: "Quality", value: "High Quality"),
            TrackerCell(heading: "Link(s)", value: "https://pillows.su/f/fb07"),
        ])
        XCTAssertFalse(foreign.isNotAvailable)

        let grind = first.songs[1]
        XCTAssertEqual(grind.title, "Grind\n(prod. Chris Lucci)")
        XCTAssertEqual(grind.displayTitle, "Grind")
        XCTAssertEqual(grind.length, "2:20")
        XCTAssertEqual(grind.leakDate, "Sep 9, 2024")
        XCTAssertEqual(grind.kind, "OG File")
        XCTAssertEqual(grind.tags, ["type:OG File", "OG File", "CDQ"])
        XCTAssertEqual(grind.notes, "")
        XCTAssertEqual(grind.playableLink, "https://api.pillows.su/api/download/6c73")
        XCTAssertEqual(grind.row, 1)
        XCTAssertEqual(grind.cell("name"), "Grind / (prod. Chris Lucci)")

        let lyfe = eras[1]
        XCTAssertEqual(lyfe.subtitle, "")
        XCTAssertEqual(lyfe.names, [])
        XCTAssertEqual(lyfe.counts, "")
        XCTAssertEqual(lyfe.songs.count, 1)
        let woah = lyfe.songs[0]
        XCTAssertEqual(woah.displayTitle, "Woah")
        XCTAssertEqual(woah.emoji, "⭐")
        XCTAssertNil(woah.kind)
        XCTAssertNil(woah.leakDate)
        XCTAssertNil(woah.link)
        XCTAssertNil(woah.playableLink)
        XCTAssertEqual(woah.tags, ["Not Available"])
        XCTAssertTrue(woah.isNotAvailable)
        XCTAssertEqual(woah.row, 2)
    }

    func testErasWithoutHeaderUseStandardColumns() {
        let rows = [["Lyfe", "Song A", "a note", "1:00", "", "", "", "", "", "", "", ""]]
        let eras = TrackerParse.eras(from: rows)
        XCTAssertEqual(eras.map(\.name), ["Lyfe"])
        XCTAssertEqual(eras[0].songs[0].length, "1:00")
        XCTAssertEqual(eras[0].songs[0].cells.map(\.heading), ["Era", "Name", "Notes", "Track Length"])
    }

    func testShortRowsAndExtraColumns() {
        let rows = [["Era", "Name"], ["X", "Song", "extra"]]
        let song = TrackerParse.eras(from: rows)[0].songs[0]
        XCTAssertEqual(song.cells, [TrackerCell(heading: "Era", value: "X"), TrackerCell(heading: "Name", value: "Song"),
                                    TrackerCell(heading: "Column 3", value: "extra")])
        XCTAssertEqual(song.tags, [])
        XCTAssertNil(song.length)
    }

    func testEraFallbackUsedWhenReleasedEraEmpty() {
        let rows = [["Rel. Era", "Rec. Era", "Name"], ["", "Aftërlyfe", "Song"], ["2093", "Aftërlyfe", "Other"]]
        XCTAssertEqual(TrackerParse.eras(from: rows).map(\.name), ["Aftërlyfe", "2093"])
    }

    func testNoErasGivesEmpty() {
        XCTAssertEqual(TrackerParse.eras(from: [header]), [])
        XCTAssertEqual(TrackerParse.eras(from: []), [])
    }

    // MARK: small rules

    func testSummaryRows() {
        XCTAssertTrue(TrackerParse.isSummaryRow("6 Total Full\n6 OG Files"))
        XCTAssertTrue(TrackerParse.isSummaryRow("3 Snippets"))
        XCTAssertTrue(TrackerParse.isSummaryRow("6 Total Full"))
        XCTAssertTrue(TrackerParse.isSummaryRow("12 Songs\n3 Extra"))
        XCTAssertTrue(TrackerParse.isSummaryRow("6 Total Full\nsomething else"))
        XCTAssertFalse(TrackerParse.isSummaryRow("2 Lyfe"))
        XCTAssertFalse(TrackerParse.isSummaryRow("530"))
        XCTAssertFalse(TrackerParse.isSummaryRow("12 Songs\nno count"))
        XCTAssertFalse(TrackerParse.isSummaryRow(""))
    }

    func testSheetValue() {
        XCTAssertEqual(TrackerParse.sheetValue("a\n\n b "), "a / b")
        XCTAssertEqual(TrackerParse.sheetValue("  "), "")
        XCTAssertEqual(TrackerParse.sheetValue("one"), "one")
    }

    func testTags() {
        XCTAssertEqual(TrackerParse.tags(kind: "OG File", available: "OG File", quality: "CD Quality"),
                       ["type:OG File", "OG File", "CDQ"])
        XCTAssertEqual(TrackerParse.tags(kind: " n/a ", available: "", quality: "cd quality"), ["CDQ"])
        XCTAssertEqual(TrackerParse.tags(kind: "Throwaway", available: "Throwaway", quality: "Lossless"),
                       ["Throwaway", "Lossless"])
        XCTAssertEqual(TrackerParse.tagLabel("type:OG File"), "OG File")
        XCTAssertEqual(TrackerParse.tagLabel("CDQ"), "CDQ")
    }

    func testCleanTitle() {
        XCTAssertEqual(TrackerParse.cleanTitle("Grind\n(prod. Chris Lucci)"), "Grind")
        XCTAssertEqual(TrackerParse.cleanTitle("⭐ Big Dog - Woah (prod. X)"), "Woah")
        XCTAssertEqual(TrackerParse.cleanTitle("Intro:"), "Intro")
        XCTAssertEqual(TrackerParse.cleanTitle("Song (PROD. Someone) [V2]"), "Song")
        XCTAssertEqual(TrackerParse.cleanTitle("Artist - "), "Artist")
        XCTAssertEqual(TrackerParse.cleanTitle("  Plain  "), "Plain")
    }

    func testLeadingEmoji() {
        XCTAssertEqual(TrackerParse.leadingEmoji("⭐ Big Dog"), "⭐")
        XCTAssertEqual(TrackerParse.leadingEmoji("  🔥🔥 Song"), "🔥🔥")
        XCTAssertEqual(TrackerParse.leadingEmoji("✨ Shine\nmore"), "✨")
        XCTAssertNil(TrackerParse.leadingEmoji("Song ⭐"))
        XCTAssertNil(TrackerParse.leadingEmoji(""))
    }

    func testPlayableLink() {
        XCTAssertEqual(TrackerParse.playableLink("https://pillows.su/f/abc123"), "https://api.pillows.su/api/download/abc123")
        XCTAssertEqual(TrackerParse.playableLink("https://youtu.be/x\n \"https://pillows.su/f/zz/\" "),
                       "https://api.pillows.su/api/download/zz")
        XCTAssertEqual(TrackerParse.playableLink("https://api.pillows.su/api/download/q1"), "https://api.pillows.su/api/download/q1")
        XCTAssertNil(TrackerParse.playableLink("https://pillows.su/f/"))
        XCTAssertNil(TrackerParse.playableLink("https://music.youtube.com/watch?v=1"))
        XCTAssertNil(TrackerParse.playableLink(""))
    }

    func testTabsFromHTML() {
        let html = #"""
        <script>items.push({name: "Unreleased", pageUrl: "https:\/\/docs.google.com\/x?headers\x3dtrue&gid=1241081326", gid: "1241081326",initialSheet: true});
        items.push({name: "Best Of \x26 More", pageUrl: "", gid: "2101310376",initialSheet: false});
        items.push({name: "Dup", pageUrl: "", gid: "1241081326",initialSheet: false});
        items.push({name: "No id", pageUrl: "", gid: "",initialSheet: false});</script>
        """#
        XCTAssertEqual(TrackerParse.tabs(fromHTML: html), [
            SheetTab(name: "Unreleased", gid: "1241081326"),
            SheetTab(name: "Best Of & More", gid: "2101310376"),
        ])
        XCTAssertEqual(TrackerParse.tabs(fromHTML: "<html></html>"), [])
    }

    func testUnescapeScript() {
        XCTAssertEqual(TrackerParse.unescapeScript(#"Best Of \x26 More"#), "Best Of & More")
        XCTAssertEqual(TrackerParse.unescapeScript(#"a\/b"#), "a/b")
        XCTAssertEqual(TrackerParse.unescapeScript("end\\"), "end")
        XCTAssertEqual(TrackerParse.unescapeScript("plain"), "plain")
    }

    func testSheetIDFromLink() {
        let id = "1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI"
        XCTAssertEqual(TrackerParse.sheetID(fromLink: "https://docs.google.com/spreadsheets/d/\(id)/edit#gid=1241081326"), id)
        XCTAssertEqual(TrackerParse.sheetID(fromLink: " https://docs.google.com/spreadsheets/d/\(id)?usp=sharing "), id)
        XCTAssertEqual(TrackerParse.sheetID(fromLink: "https://docs.google.com/spreadsheets/d/\(id)"), id)
        XCTAssertEqual(TrackerParse.sheetID(fromLink: "  \(id)\n"), id)
        XCTAssertNil(TrackerParse.sheetID(fromLink: "https://docs.google.com/spreadsheets/d/e/2PACX-1vabc/pubhtml"))
        XCTAssertNil(TrackerParse.sheetID(fromLink: "hello"))
        XCTAssertNil(TrackerParse.sheetID(fromLink: "https://example.com/a b"))
    }

    func testGidFromLink() {
        XCTAssertEqual(TrackerParse.gid(fromLink: "https://docs.google.com/spreadsheets/d/x/edit#gid=1241081326"), "1241081326")
        XCTAssertEqual(TrackerParse.gid(fromLink: "https://x/edit?gid=5&a=1"), "5")
        XCTAssertNil(TrackerParse.gid(fromLink: "https://docs.google.com/spreadsheets/d/x/edit"))
        XCTAssertNil(TrackerParse.gid(fromLink: "gid=x"))
    }

    func testSheetTitle() {
        XCTAssertEqual(TrackerParse.sheetTitle(fromHTML: "<head><title>Yeat Trackër - Google Drive</title></head>"), "Yeat Trackër")
        XCTAssertEqual(TrackerParse.sheetTitle(fromHTML: "<title>A &amp; B - Google Sheets</title>"), "A & B")
        XCTAssertEqual(TrackerParse.sheetTitle(fromHTML: "<title> Plain </title>"), "Plain")
        XCTAssertNil(TrackerParse.sheetTitle(fromHTML: "<title> - Google Drive</title>"))
        XCTAssertNil(TrackerParse.sheetTitle(fromHTML: "<html></html>"))
    }
}
