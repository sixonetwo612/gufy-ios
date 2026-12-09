import Foundation

// Batch 9a (B1, hard): reads a tracker sheet (desktop: secret_player/src/main.rs, SheetColumns, eras_from_csv,
// is_sheet_summary_row, SongTags::from_cells, clean_track_title, leading_song_emoji, resolve_playable_url,
// parse_sheet_tabs, unescape_script_text). Pure functions, no network. Pinned by Tests/TrackerParseTests.swift.
enum TrackerParse {
    // Which column holds what. `era` and `name` always exist; the rest may be missing from a sheet.
    struct Columns: Equatable {
        var era: Int
        var eraFallback: Int?   // the recorded era, used when the era cell is empty
        var name: Int
        var notes: Int?
        var length: Int?
        var date: Int?
        var fileDate: Int?
        var preview: Int?
        var ogLeak: Int?
        var kind: Int?
        var available: Int?
        var quality: Int?
        var link: Int?

        // Used when no row of the sheet is a header.
        static let standard = Columns(era: 0, eraFallback: nil, name: 1, notes: 2, length: 3, date: 6, fileDate: 4,
                                      preview: 5, ogLeak: 7, kind: 8, available: 9, quality: 10, link: 11)
    }

    // Headings used for a song's cells when no row is a header.
    static let standardHeadings = ["Era", "Name", "Notes", "Track Length", "File Date", "First Preview", "Leak Date",
                                   "OG File Leak Date", "Type", "Available Length", "Quality", "Link(s)"]

    // The prefix that marks a tag from the Type column ("type:OG File"), so it differs from the same words in
    // the Available Length column. Show tags with `tagLabel`.
    static let typePrefix = "type:"

    // The columns, if `row` is a header row, else nil.
    // Each label is the cell's first line, trimmed, lowercased. Each column is the FIRST label that matches:
    //   recorded = "era" or "rec. era"; released = "rel. era"; era = released ?? recorded (none -> nil, not a header)
    //   eraFallback = recorded ?? era
    //   name = "name" or "song name" (none -> nil, not a header)
    //   notes: starts with "notes"; length: contains "length"; date: "leak date" or "date"; fileDate: "file date";
    //   preview: "first preview"; ogLeak: "og file leak date"; kind: "type"; available: "available length";
    //   quality: "quality"; link: starts with "link" or is "main link".
    static func columns(fromHeader row: [String]) -> Columns? {
        // TODO(B1)
        return nil
    }

    // The eras of a tab, in the order each era name first appears. `rows` come from CSVTable.parse.
    // Columns: the first row for which columns(fromHeader:) is non-nil, else Columns.standard. Headings: that row's
    // cells' first lines, trimmed, else standardHeadings; a missing heading is "Column N" (N = column index + 1).
    // For each row, in order:
    //  1. If isSummaryRow(first cell trimmed): remember a pending summary for the NEXT new era —
    //     names = the name cell's lines after the first, trimmed, empty ones dropped; subtitle = names joined ", ";
    //     story = the longest cell (by characters, trimmed; first one on a tie) among columns other than 0, name and
    //     notes; timeline = sheetValue(notes cell); counts = first cell's non-empty trimmed lines joined ", ".
    //     A later summary row replaces an unused pending one. Go to the next row.
    //  2. Era name = the first non-empty trimmed value of [cell(era), cell(eraFallback)]; none -> skip the row.
    //  3. Skip a header row (columns(fromHeader:) non-nil), a row whose trimmed title is empty, and a row whose title is
    //     "Name" and length cell is "Track Length" (both ignoring case).
    //  4. A new era name starts a TrackerEra (taking and clearing the pending summary; empty fields if none).
    //  5. Append a TrackerSong (see TrackerModels.swift for each field): title = trimmed name cell;
    //     displayTitle = cleanTitle(title); emoji = leadingEmoji(title); length = trimmed length cell or nil if empty;
    //     leakDate = trimmed date cell, nil if empty or "N/A" (any case); kind = trimmed type cell, same nil rule;
    //     tags = tags(kind:available:quality:) of the raw cells; notes = sheetValue(notes cell);
    //     link = first line of the link cell that (trimmed, quotes trimmed) starts with "http"; playableLink =
    //     playableLink(link cell); row = running song counter from 0; cells = every cell whose sheetValue is
    //     non-empty and not "N/A" (any case), as (heading, sheetValue).
    // A missing cell (short row, or a nil column) reads as "".
    // Returns [] when no era was found (the UI then shows TrackerText.noEras).
    static func eras(from rows: [[String]]) -> [TrackerEra] {
        // TODO(B1)
        return []
    }

    // Whether a first cell is an era's summary block ("6 Total Full\n6 OG Files\n...").
    // Lines = the cell's lines, trimmed, empty ones dropped. A line is "counted" when its first word parses as a
    // non-negative whole number and a second word follows.
    // True when there are 2+ lines and all are counted; also true when ANY line is a count followed by a label
    // (the remaining words joined by one space, lowercased) that is one of: "total full", "og files", "edited",
    // "tagged", "partial", "snippets", "unavailable".
    // "6 Total Full\n3 Snippets" -> true, "3 Snippets" -> true, "2 Lyfe" -> false, "530" -> false, "" -> false.
    // (Written in the contract: EraImages uses it too.)
    static func isSummaryRow(_ firstCell: String) -> Bool {
        let lines = firstCell.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return false }
        let labels: Set<String> = ["total full", "og files", "edited", "tagged", "partial", "snippets", "unavailable"]
        var counted = 0
        for line in lines {
            let words = line.split(whereSeparator: { $0.isWhitespace })
            guard words.count >= 2, words[0].allSatisfy({ $0.isASCII && $0.isNumber }) else { continue }
            counted += 1
            if labels.contains(words.dropFirst().joined(separator: " ").lowercased()) { return true }
        }
        return lines.count >= 2 && counted == lines.count
    }

    // A cell as one line: its lines trimmed, empty ones dropped, joined with " / ". "a\n\n b " -> "a / b".
    static func sheetValue(_ cell: String) -> String {
        // TODO(B1)
        return ""
    }

    // Tags from the Type, Available Length and Quality cells, in that order.
    // Each cell is trimmed; empty and "N/A" (any case) are skipped. "CD Quality" (any case) becomes "CDQ".
    // In the Type cell, "OG File" (any case) becomes typePrefix + "OG File"; other cells keep their trimmed text.
    // A tag already in the list is not added again.
    // ("OG File", "OG File", "CD Quality") -> ["type:OG File", "OG File", "CDQ"].
    static func tags(kind: String, available: String, quality: String) -> [String] {
        // TODO(B1)
        return []
    }

    // A tag as shown: without typePrefix. "type:OG File" -> "OG File".
    static func tagLabel(_ tag: String) -> String {
        tag.hasPrefix(typePrefix) ? String(tag.dropFirst(typePrefix.count)) : tag
    }

    // A song title as shown: the first line, trimmed, without a leading emoji (leadingEmoji + the spaces after it);
    // cut before "(prod." (found ignoring case) and trimmed; if it contains " - ", the part after the first " - ",
    // trimmed, when that part is not empty; then trailing spaces, "-" and ":" removed.
    // "Grind\n(prod. Chris Lucci)" -> "Grind"; "⭐ Big Dog - Woah (prod. X)" -> "Woah"; "Intro:" -> "Intro".
    static func cleanTitle(_ title: String) -> String {
        // TODO(B1)
        return title
    }

    // The emoji a title starts with: the first whitespace-separated word of the first line (leading spaces
    // skipped), if that word's first scalar is in U+1F000...U+1FAFF, U+2600...U+27FF or U+2B00...U+2BFF.
    // The whole word is returned ("⭐" for "⭐ Big Dog"; "🔥🔥" for "🔥🔥 Song"); "Song ⭐" -> nil.
    static func leadingEmoji(_ title: String) -> String? {
        // TODO(B1)
        return nil
    }

    // A direct download address from a link cell: the first line (trimmed, then '"' trimmed from both ends) that
    // either starts with "https://pillows.su/f/" — the rest with '/' trimmed from both ends is the id; an empty id
    // gives nothing for that line — giving "https://api.pillows.su/api/download/<id>", or already starts with
    // "https://api.pillows.su/api/download/" (returned as is). Nil when no line qualifies.
    static func playableLink(_ linkCell: String) -> String? {
        // TODO(B1)
        return nil
    }

    // The tabs of a sheet from its htmlview page. Repeatedly: find `items.push({name: "`; the name runs to the next
    // '"' and is unescapeScript'ed; then find `gid: "` after it and take the ASCII digits that follow.
    // Stop when either is missing. Skip an empty gid and a gid already listed.
    static func tabs(fromHTML html: String) -> [SheetTab] {
        // TODO(B1)
        return []
    }

    // Undoes the page script's escapes: "\xHH" -> that byte as a character (Latin-1 range), "\<c>" -> c, a lone
    // trailing "\" is dropped. "Best Of \x26 More" -> "Best Of & More"; "a\/b" -> "a/b".
    static func unescapeScript(_ text: String) -> String {
        // TODO(B1)
        return text
    }

    // The sheet id in a pasted link, or the text itself if it already is an id. The text is trimmed first.
    // Link: the part after "/spreadsheets/d/" up to the next '/', '?' or '#'; "e" (a published link, which cannot
    // be exported) gives nil. Bare id: the trimmed text when it is 25+ characters of letters, digits, '-' and '_'.
    // Anything else -> nil.
    static func sheetID(fromLink text: String) -> String? {
        // TODO(B1)
        return nil
    }

    // The tab id in a pasted link: the ASCII digits right after the first "gid=" ("#gid=12", "?gid=12&x"), else nil.
    static func gid(fromLink text: String) -> String? {
        // TODO(B1)
        return nil
    }

    // The sheet's name from its htmlview page: the text inside the first <title>...</title>, with &amp; &quot; &#39;
    // &lt; &gt; decoded, trimmed; then "- Google Drive" or "- Google Sheets" removed from its end and trimmed again.
    // Nil when missing or empty.
    // "<title>Yeat Trackër - Google Drive</title>" -> "Yeat Trackër".
    static func sheetTitle(fromHTML html: String) -> String? {
        // TODO(B1)
        return nil
    }

    // Where a sheet's data lives (all public, no sign-in).
    static func csvURL(sheet: String, gid: String) -> URL {
        URL(string: "https://docs.google.com/spreadsheets/d/\(sheet)/export?format=csv&gid=\(gid)")!
    }

    // Fallback when the export address fails: the sheet's FIRST tab only.
    static func gvizURL(sheet: String) -> URL {
        URL(string: "https://docs.google.com/spreadsheets/d/\(sheet)/gviz/tq?tqx=out:csv&headers=0")!
    }

    // The page that lists the tabs and the sheet's title.
    static func htmlviewURL(sheet: String) -> URL {
        URL(string: "https://docs.google.com/spreadsheets/d/\(sheet)/htmlview")!
    }

    // One tab as an HTML table, with its pictures (for EraImages).
    static func tabPageURL(sheet: String, gid: String) -> URL {
        URL(string: "https://docs.google.com/spreadsheets/d/\(sheet)/htmlview/sheet?headers=true&gid=\(gid)")!
    }
}
