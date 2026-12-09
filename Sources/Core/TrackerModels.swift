import Foundation

// Batch 9a: a "tracker" is a fan-made Google Sheet listing an artist's songs era by era, unreleased ones too
// (desktop: tracker_rich.rs, tracker_rich_era.rs). These are the shared types; TrackerParse reads a sheet,
// TrackerNews compares two reads, TrackerMatch finds a sheet song in the library.

// A saved tracker sheet.
struct TrackerSource: Codable, Hashable, Identifiable {
    var sheetID: String     // the long id in docs.google.com/spreadsheets/d/<id>/...
    var artist: String      // whose songs, as the library names the artist ("Yeat")
    var name: String        // what the user sees ("Yeat Tracker"); the sheet's own title when it was added
    var eraGid: String      // the tab with the eras (the "Unreleased" tab); "0" = the sheet's first tab

    var id: String { sheetID }

    // A fresh install starts with the public Yeat community sheet.
    static let defaults: [TrackerSource] = [
        TrackerSource(sheetID: "1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI", artist: "Yeat",
                      name: "Yeat Tracker", eraGid: "1241081326"),
    ]
}

// One tab of a sheet.
struct SheetTab: Codable, Hashable, Identifiable {
    var name: String        // "Unreleased"
    var gid: String         // digits only, "1241081326"

    var id: String { gid }

    // The default Yeat sheet's tabs, shown before (or if) the tab list cannot be fetched.
    static let yeatDefaults: [SheetTab] = [
        SheetTab(name: "Unreleased", gid: "1241081326"),
        SheetTab(name: "Released", gid: "1617341558"),
        SheetTab(name: "Recent", gid: "1823522157"),
        SheetTab(name: "Best Of", gid: "2101310376"),
        SheetTab(name: "Special", gid: "559352580"),
        SheetTab(name: "Grails", gid: "993561083"),
        SheetTab(name: "Fully Leaked", gid: "1811751102"),
        SheetTab(name: "Unleaked", gid: "912811636"),
        SheetTab(name: "Unheard", gid: "1095546018"),
        SheetTab(name: "Snippets/Partials", gid: "1806489895"),
        SheetTab(name: "OG Files (Unreleased)", gid: "208053736"),
        SheetTab(name: "OG Files (Released)", gid: "881903839"),
    ]
}

// One cell of a song's row, with its column heading ("Quality" -> "CD Quality").
struct TrackerCell: Codable, Hashable {
    var heading: String
    var value: String
}

// One song row of a tracker sheet.
struct TrackerSong: Codable, Hashable, Identifiable {
    var title: String           // the name cell as written, trimmed (may have several lines: credits, other names)
    var displayTitle: String    // TrackerParse.cleanTitle(title): "Grind" for "Grind\n(prod. Chris Lucci)"
    var emoji: String?          // the emoji the title starts with ("⭐"), if any
    var length: String?         // track length cell ("2:20"); nil when empty
    var leakDate: String?       // leak date cell; nil when empty or "N/A"
    var kind: String?           // the Type cell ("OG File", "Throwaway"); nil when empty or "N/A"
    var tags: [String]          // TrackerParse.tags(kind:available:quality:)
    var notes: String           // TrackerParse.sheetValue of the notes cell ("" when none)
    var link: String?           // first line of the link cell that starts with "http", trimmed
    var playableLink: String?   // TrackerParse.playableLink(linkCell): a direct download address, if the sheet has one
    var row: Int                // 0, 1, 2... in sheet order, counting song rows only (unique within one parse)
    var cells: [TrackerCell]    // every non-empty, non-"N/A" cell, in column order, value = TrackerParse.sheetValue

    var id: Int { row }

    // The sheet says there is no audio of it: a tag is "Not Available", "Rumored" or "Confirmed" (any case).
    var isNotAvailable: Bool {
        tags.contains { ["not available", "rumored", "confirmed"].contains($0.lowercased()) }
    }

    // The value of the cell under `heading` (compared without case), if the row has one.
    func cell(_ heading: String) -> String? {
        cells.first { $0.heading.caseInsensitiveCompare(heading) == .orderedSame }?.value
    }
}

// One era of a tracker: a group of songs under an era name, with the era's summary row if the sheet has one.
struct TrackerEra: Codable, Hashable, Identifiable {
    var name: String            // "530"
    var subtitle: String        // names joined with ", " ("" when no summary row)
    var names: [String]         // other names and label credit from the summary row's name cell (lines after the first)
    var story: String           // the summary row's write-up (its longest other cell)
    var timeline: String        // the summary row's notes cell, as sheetValue
    var counts: String          // the summary row's first cell lines joined with ", " ("6 Total Full, 6 OG Files, ...")
    var songs: [TrackerSong]

    var id: String { name }
}

// What a news item says happened (desktop: tracker_news.rs).
enum TrackerNewsKind: String, Codable, CaseIterable {
    case newEra, newSong, changed, gone

    var label: String {
        switch self {
        case .newEra: return "New era"
        case .newSong: return "New song"
        case .changed: return "Changed"
        case .gone: return "Taken off"
        }
    }
}

// One thing that changed on a tracker tab between two reads.
struct TrackerNewsItem: Codable, Hashable {
    var at: Double              // unix seconds of the read that found it
    var kind: TrackerNewsKind
    var era: String
    var title: String           // the song's displayTitle, or the era name for .newEra
    var detail: String          // "3 songs", "Quality: CD Quality; Leak Date: cleared", "OG File · Lossless · Sep 9, 2024"
}

// The news of one tracker tab, saved as JSON (Application Support/trackers/news_<sheet>_<gid>.json).
struct TrackerNewsFeed: Codable, Equatable {
    var items: [TrackerNewsItem] = []   // oldest first
    var seenAt: Double = 0              // unix seconds the user last opened the news page

    // Items found after the user last looked.
    var unseen: [TrackerNewsItem] { items.filter { $0.at > seenAt } }

    // Eras with unseen news (for the "New" badge on era tiles).
    var unseenEras: Set<String> { Set(unseen.map(\.era)) }
}

// A tracker page pushed onto a tab's stack (PageRoute.tracker).
enum TrackerRoute: Hashable {
    case list                               // all saved trackers
    case sheet(String)                      // one tracker's tabs, as tables (sheetID)
    case eras(String)                       // the era grid of a tracker's era tab (sheetID)
    case era(sheet: String, era: String)    // one era's songs
    case news(String)                       // a tracker's news feed (sheetID)
}

enum TrackerText {
    // The count line under an era: "12 songs · 3 playable", "1 song"; the playable part only when above 0.
    static func countLine(songs: Int, playable: Int) -> String {
        let songsPart = songs == 1 ? "1 song" : "\(songs) songs"
        return playable > 0 ? "\(songsPart) · \(playable) playable" : songsPart
    }

    // Shown when a tab has no eras.
    static let noEras = "No eras were found in that sheet. Check the link and its tab."
}
