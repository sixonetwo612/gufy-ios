import Foundation

// Batch 9a (B3): the made-up tracker the demo (-FakePlex) shows, so UI tests never use the network.
// Built directly as values (not through TrackerParse). The artist exists in FakeLibrary, and two songs
// ("Golden Hour", "Afterglow") share their names with library songs, so they can be matched and played.
enum TrackerDemo {
    static let source = TrackerSource(sheetID: "demo-tracker-sheet", artist: "Aurora Vale",
                                      name: "Aurora Vale Tracker", eraGid: "1")

    static let tabs = [SheetTab(name: "Unreleased", gid: "1"), SheetTab(name: "Released", gid: "2")]

    private static func song(_ row: Int, _ title: String, emoji: String? = nil, length: String?, date: String?,
                             kind: String?, tags: [String], notes: String = "", link: String? = nil,
                             cells: [TrackerCell] = []) -> TrackerSong {
        TrackerSong(title: title, displayTitle: title, emoji: emoji, length: length, leakDate: date, kind: kind,
                    tags: tags, notes: notes, link: link, playableLink: nil, row: row, cells: cells)
    }

    static let eras: [TrackerEra] = [
        TrackerEra(
            name: "Orchard Tapes", subtitle: "Early demos, Night Orchard Sessions", names: ["Night Orchard Sessions"],
            story: "Home recordings made before the first album. Most of them leaked in one folder.",
            timeline: "Recorded 2018, leaked 2020", counts: "4 Total Full, 1 OG Files",
            songs: [
                song(0, "Golden Hour", emoji: "⭐", length: "3:12", date: "Sep 9, 2024", kind: "OG File",
                     tags: ["type:OG File", "CDQ"], notes: "The first song written for the album."),
                song(1, "Afterglow", length: "2:48", date: "Jan 4, 2023", kind: "Throwaway", tags: ["Lossless"]),
                song(2, "Hidden Garden", length: "1:55", date: nil, kind: "Snippet", tags: ["Partial"],
                     link: "https://example.com/hidden-garden"),
                song(3, "Lost Letter", length: nil, date: nil, kind: nil, tags: ["Not Available"]),
            ]),
        // Matches album-1 "Glass Coast" (the full-art album the look UI tests play), so the Time, Roster and X-ray
        // screenshots draw tracker facts: counts, dated timeline, and two versions of its first song "Silver Lines".
        TrackerEra(
            name: "Glass Coast Demos", subtitle: "", names: ["Glass Coast"],
            story: "Rough ideas for the second album.",
            timeline: "Sep 8, 2021 Glass Coast announced\nJun 3, 2022 Glass Coast officially released\n"
                + "Mar 2, 2025 Two demos leak",
            counts: "6 Total Full, 4 OG Files, 2 Snippets, 3 Unreleased",
            songs: [
                song(4, "Silver Lines [V1]", length: "1:10", date: "Nov 21, 2021", kind: "Demo", tags: ["Snippet"],
                     cells: [TrackerCell(heading: "Available Length", value: "Snippet"),
                             TrackerCell(heading: "Quality", value: "Recording")]),
                song(5, "Silver Lines [V2]", length: "3:01", date: "Mar 2, 2025", kind: "OG File", tags: ["type:OG File"],
                     notes: "Alternate mix with a longer intro.",
                     cells: [TrackerCell(heading: "Available Length", value: "OG File"),
                             TrackerCell(heading: "Quality", value: "CD Quality")]),
            ]),
        // No library songs: the "playable" filter hides it (TrackerUITests).
        TrackerEra(
            name: "Harbor Sessions", subtitle: "", names: [],
            story: "Sessions by the water.", timeline: "", counts: "2 Total Full",
            songs: [
                song(6, "Salt Air", length: "2:30", date: "Mar 2, 2025", kind: "OG File", tags: ["type:OG File"],
                     link: "https://example.com/salt-air"),
                song(7, "Harbor Wire", length: "3:01", date: "Mar 2, 2025", kind: "OG File", tags: ["type:OG File"]),
            ]),
    ]

    // Two things found on the "last read": a new era and a new song, both unseen.
    static let feed = TrackerNewsFeed(
        items: [
            TrackerNewsItem(at: 1_700_000_000, kind: .newSong, era: "Orchard Tapes", title: "Afterglow",
                            detail: "Throwaway · Jan 4, 2023"),
            TrackerNewsItem(at: 1_700_086_400, kind: .newEra, era: "Glass Coast Demos", title: "Glass Coast Demos",
                            detail: "2 songs"),
            TrackerNewsItem(at: 1_700_086_500, kind: .changed, era: "Orchard Tapes", title: "Golden Hour",
                            detail: "Quality: CD Quality"),
        ],
        seenAt: 0)
}
