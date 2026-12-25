import XCTest
@testable import GufyPlayer

// Pins Sources/Core/TrackerFacts.swift: the tracker facts the Time, Roster and X-ray looks draw from.
final class TrackerFactsTests: XCTestCase {

    private func d(_ y: Int, _ m: Int? = nil, _ day: Int? = nil) -> FactDate { FactDate(year: y, month: m, day: day) }

    private func row(_ row: Int, _ title: String, leak: String? = nil, kind: String? = nil, cells: [TrackerCell] = [],
                     tags: [String] = [], notes: String = "") -> TrackerSong {
        TrackerSong(title: title, displayTitle: TrackerParse.cleanTitle(title), emoji: nil, length: nil, leakDate: leak,
                    kind: kind, tags: tags, notes: notes, link: nil, playableLink: nil, row: row, cells: cells)
    }

    // MARK: dates

    func testWholeCellDates() {
        XCTAssertEqual(TrackerFacts.date("Feb 16, 2024"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("February 16 2024"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("Sept 9, 2024"), d(2024, 9, 9))
        XCTAssertEqual(TrackerFacts.date("2/16/2024"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("2/16/24"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("2024-02-16"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("Feb 2024"), d(2024, 2))
        XCTAssertEqual(TrackerFacts.date("2024"), d(2024))
        XCTAssertEqual(TrackerFacts.date("~2023"), d(2023))
        XCTAssertEqual(TrackerFacts.date("  Dec 28th, 2024 "), d(2024, 12, 28))
        XCTAssertEqual(TrackerFacts.date("Feb 16, 2024\n(OG)"), d(2024, 2, 16))
        XCTAssertEqual(TrackerFacts.date("Feb 29, 2024"), d(2024, 2, 29))
        XCTAssertEqual(TrackerFacts.date("Feb 29, 2000"), d(2000, 2, 29))
    }

    func testBadDatesAreDroppedNotGuessed() {
        for bad in ["Feb 30, 2024", "Feb 29, 2023", "Feb 29, 1900", "Apr 31, 2024", "13/1/2024", "N/A", "", "TBA",
                    "Feb 16, 2024 maybe", "Recorded 2018", "Decided 2020", "1899", "2101", "20245", "Ma 3, 2024"] {
            XCTAssertNil(TrackerFacts.date(bad), bad)
        }
    }

    func testDateTextAndOrder() {
        XCTAssertEqual(d(2024, 2, 16).text, "Feb 16, 2024")
        XCTAssertEqual(d(2024, 9).text, "Sep 2024")
        XCTAssertEqual(d(2024).text, "2024")
        XCTAssertTrue(d(2024) < d(2024, 1))
        XCTAssertTrue(d(2024, 1) < d(2024, 1, 1))
        XCTAssertTrue(d(2023, 12, 31) < d(2024))
        XCTAssertFalse(d(2024, 2, 16) < d(2024, 2, 16))
    }

    func testLeadingDate() {
        let a = TrackerFacts.leadingDate("Sep 8, 2023 Lyfestyle Corporation announced")
        XCTAssertEqual(a?.date, d(2023, 9, 8))
        XCTAssertEqual(a?.rest, "Lyfestyle Corporation announced")
        let b = TrackerFacts.leadingDate("2024: 2093 released")
        XCTAssertEqual(b?.date, d(2024))
        XCTAssertEqual(b?.rest, "2093 released")
        let c = TrackerFacts.leadingDate("Feb 16, 2024 - 2093 officially releases")
        XCTAssertEqual(c?.date, d(2024, 2, 16))
        XCTAssertEqual(c?.rest, "2093 officially releases")
        XCTAssertNil(TrackerFacts.leadingDate("Recorded 2018, leaked 2020"))
    }

    func testMonthNamesAndDays() {
        XCTAssertEqual(TrackerFacts.monthNumber("Sep"), 9)
        XCTAssertEqual(TrackerFacts.monthNumber("SEPTEMBER"), 9)
        XCTAssertEqual(TrackerFacts.monthNumber("sept"), 9)
        XCTAssertEqual(TrackerFacts.monthNumber("May"), 5)
        XCTAssertNil(TrackerFacts.monthNumber("Ma"))
        XCTAssertNil(TrackerFacts.monthNumber("Mayday"))
        XCTAssertEqual(TrackerFacts.daysIn(month: 2, year: 2024), 29)
        XCTAssertEqual(TrackerFacts.daysIn(month: 2, year: 2023), 28)
        XCTAssertEqual(TrackerFacts.daysIn(month: 2, year: 1900), 28)
        XCTAssertEqual(TrackerFacts.daysIn(month: 2, year: 2000), 29)
        XCTAssertEqual(TrackerFacts.daysIn(month: 4, year: 2024), 30)
        XCTAssertEqual(TrackerFacts.daysIn(month: 12, year: 2024), 31)
    }

    // Many random real days, written in every form, read back as the same day.
    func testEveryRealDayReadsBackInEveryForm() {
        var rng = SystemRandomNumberGenerator()
        let long = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                    "November", "December"]
        for _ in 0..<500 {
            let year = Int.random(in: 1900...2100, using: &rng)
            let month = Int.random(in: 1...12, using: &rng)
            let day = Int.random(in: 1...TrackerFacts.daysIn(month: month, year: year), using: &rng)
            let want = d(year, month, day)
            let forms = ["\(FactDate.monthNames[month - 1]) \(day), \(year)", "\(long[month - 1]) \(day) \(year)",
                         "\(month)/\(day)/\(year)", "\(year)-\(month)-\(day)", want.text]
            for form in forms { XCTAssertEqual(TrackerFacts.date(form), want, form) }
            XCTAssertEqual(TrackerFacts.date("\(long[month - 1]) \(year)"), d(year, month))
            XCTAssertNil(TrackerFacts.date("\(FactDate.monthNames[month - 1]) \(TrackerFacts.daysIn(month: month, year: year) + 1), \(year)"))
        }
    }

    // MARK: timeline

    func testEventsOldestFirstSkippingUndatedLines() {
        let timeline = "Feb 16, 2024: 2093 released\nRecorded at home\n- Sep 8, 2023 Lyfestyle Corporation announced\n"
            + "• 2024 tour\nFeb 16, 2024 deluxe out\nMar 1, 2025"
        XCTAssertEqual(TrackerFacts.events(timeline), [
            DatedEvent(date: d(2023, 9, 8), text: "Lyfestyle Corporation announced"),
            DatedEvent(date: d(2024), text: "tour"),
            DatedEvent(date: d(2024, 2, 16), text: "2093 released"),
            DatedEvent(date: d(2024, 2, 16), text: "deluxe out"),
        ])
        XCTAssertEqual(TrackerFacts.events(""), [])
        XCTAssertEqual(TrackerFacts.events("Recorded 2018, leaked 2020"), [])
    }

    func testReleasedIsTheNewestReleaseEvent() {
        let events = [DatedEvent(date: d(2023), text: "Release date set"),
                      DatedEvent(date: d(2023, 9, 8), text: "announced"),
                      DatedEvent(date: d(2024, 2, 16), text: "2093 officially releases"),
                      DatedEvent(date: d(2025), text: "55 still unreleased")]
        XCTAssertEqual(TrackerFacts.released(events), d(2024, 2, 16))
        XCTAssertNil(TrackerFacts.released([DatedEvent(date: d(2024), text: "55 still Unreleased")]))
        XCTAssertNil(TrackerFacts.released([]))
    }

    // MARK: counts

    func testTally() {
        XCTAssertEqual(TrackerFacts.tally("50 Total Full, 43 OG Files, 13 Snippets, 55 Unreleased"),
                       EraTally(full: 50, ogFiles: 43, snippets: 13, unreleased: 55))
        XCTAssertEqual(TrackerFacts.tally("4 Total Full, 1 OG Files"), EraTally(full: 4, ogFiles: 1))
        XCTAssertEqual(TrackerFacts.tally("6 OG File(s)\n2 Full"), EraTally(full: 2, ogFiles: 6))
        XCTAssertEqual(TrackerFacts.tally("3 Full, 9 Full"), EraTally(full: 3))
        XCTAssertTrue(TrackerFacts.tally("Stems: 3, Tagged 2").isEmpty)
        XCTAssertTrue(TrackerFacts.tally("").isEmpty)
        XCTAssertFalse(EraTally(snippets: 0).isEmpty)
    }

    // MARK: versions

    func testVersionNumber() {
        XCTAssertEqual(TrackerFacts.versionNumber("Psycho CEO [V2]"), 2)
        XCTAssertEqual(TrackerFacts.versionNumber("Song (v 10)"), 10)
        XCTAssertEqual(TrackerFacts.versionNumber("Song [V1] [V3]"), 1)
        XCTAssertNil(TrackerFacts.versionNumber("Song"))
        XCTAssertNil(TrackerFacts.versionNumber("V2 Song"))
        XCTAssertNil(TrackerFacts.versionNumber("Song [Version 2]"))
    }

    private var psycho: EraFacts {
        TrackerFacts.era(TrackerEra(
            name: "2093", subtitle: "", names: [], story: "Yeat announced the label. 2093 came out.",
            timeline: "Sep 8, 2023 Lyfestyle Corporation announced\nFeb 16, 2024 2093 officially releases",
            counts: "50 Total Full, 43 OG Files, 13 Snippets, 55 Unreleased",
            songs: [
                row(0, "Psycho CEO [V2]\n(prod. OJ2Milly)", leak: "Aug 25, 2025", kind: "Master",
                    cells: [TrackerCell(heading: "Available Length", value: "OG File"),
                            TrackerCell(heading: "Quality", value: "Lossless"),
                            TrackerCell(heading: "File Date", value: "Jan 3, 2024")],
                    notes: "Alternate mix."),
                row(1, "Power Trip", leak: "N/A"),
                row(2, "Psycho CEO [V1]", leak: "Dec 28, 2024", kind: "Demo", tags: ["Not Available"]),
                row(3, "Psycho CEO", leak: "Dec 28, 2023"),
                row(4, "If We being real [V1]", leak: "Dec 28, 2023"),
            ]))
    }

    func testEraFacts() {
        let era = psycho
        XCTAssertEqual(era.name, "2093")
        XCTAssertEqual(era.tally, EraTally(full: 50, ogFiles: 43, snippets: 13, unreleased: 55))
        XCTAssertEqual(era.events.map(\.date), [d(2023, 9, 8), d(2024, 2, 16)])
        XCTAssertEqual(era.released, d(2024, 2, 16))
        XCTAssertEqual(era.songs.map(\.id), [0, 1, 2, 3, 4])

        let v2 = era.songs[0]
        XCTAssertEqual(v2.title, "Psycho CEO [V2]")
        XCTAssertEqual(v2.base, ["psycho", "ceo"])
        XCTAssertEqual(v2.version, 2)
        XCTAssertEqual(v2.versionLabel, "V2")
        XCTAssertEqual(v2.leaked, d(2025, 8, 25))
        XCTAssertEqual(v2.recorded, d(2024, 1, 3))
        XCTAssertEqual(v2.kind, "Master")
        XCTAssertEqual(v2.available, "OG File")
        XCTAssertEqual(v2.quality, "Lossless")
        XCTAssertEqual(v2.detail, "OG File, Lossless")
        XCTAssertEqual(v2.notes, "Alternate mix.")
        XCTAssertTrue(v2.isAvailable)
        XCTAssertFalse(era.songs[2].isAvailable)
        XCTAssertNil(era.songs[1].leaked)
        XCTAssertEqual(era.songs[1].versionLabel, "")
        XCTAssertEqual(era.songs[1].detail, "")
    }

    func testVersionsAndMatching() {
        let era = psycho
        XCTAssertEqual(era.versions(of: era.songs[0]).map(\.id), [3, 2, 0])
        XCTAssertEqual(era.versions(of: era.songs[1]).map(\.id), [1])
        XCTAssertEqual(era.song(matching: "Psycho CEO [V2]")?.id, 0)
        XCTAssertEqual(era.song(matching: "Psycho CEO")?.id, 3)
        XCTAssertEqual(era.song(matching: "psycho ceo (V9)")?.id, 0)
        XCTAssertEqual(era.song(matching: "Power Trip")?.id, 1)
        XCTAssertNil(era.song(matching: "Other"))
        XCTAssertNil(era.song(matching: "!!!"))
    }

    func testLeaksNewestFirst() {
        XCTAssertEqual(psycho.leaks.map(\.id), [0, 2, 3, 4])
    }

    func testOnThisDay() {
        let era = psycho
        let other = EraFacts(name: "Older", tally: EraTally(), events: [], released: nil, story: "",
                             songs: [TrackedSong(id: 9, title: "Old", base: ["old"], version: nil, leaked: d(2023, 12, 28),
                                                 recorded: nil, kind: nil, available: nil, quality: nil, notes: "",
                                                 isAvailable: true)])
        // Two songs leaked Dec 28, 2023 in 2093 (rows 3 and 4): the earlier row wins; the 2024 one is newer.
        let hit = TrackerFacts.onThisDay(month: 12, day: 28, year: 2026, eras: [era, other])
        XCTAssertEqual(hit?.song.id, 3)
        XCTAssertEqual(hit?.era, "2093")
        XCTAssertEqual(hit?.yearsAgo, 3)
        XCTAssertEqual(TrackerFacts.onThisDay(month: 12, day: 28, year: 2026, eras: [other, era])?.era, "Older")
        // Only earlier years count.
        XCTAssertNil(TrackerFacts.onThisDay(month: 12, day: 28, year: 2023, eras: [era]))
        XCTAssertEqual(TrackerFacts.onThisDay(month: 12, day: 28, year: 2024, eras: [era])?.yearsAgo, 1)
        XCTAssertNil(TrackerFacts.onThisDay(month: 1, day: 1, year: 2026, eras: [era]))
    }

    // The demo tracker (UI tests) has facts for album-1 "Glass Coast", so the looks' CI screenshots draw them.
    func testDemoTrackerHasFactsForGlassCoast() {
        let era = TrackerFacts.era(TrackerDemo.eras[1])
        XCTAssertEqual(era.tally, EraTally(full: 6, ogFiles: 4, snippets: 2, unreleased: 3))
        XCTAssertEqual(era.events.count, 3)
        XCTAssertEqual(era.released, d(2022, 6, 3))
        XCTAssertEqual(era.song(matching: "Silver Lines")?.versionLabel, "V2")
        XCTAssertEqual(era.versions(of: era.song(matching: "Silver Lines")!).map(\.versionLabel), ["V1", "V2"])
    }
}
