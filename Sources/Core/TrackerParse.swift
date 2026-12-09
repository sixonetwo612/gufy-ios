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
        let labels = row.map { trimmedFirstLine($0).lowercased() }
        func first(_ test: (String) -> Bool) -> Int? { labels.firstIndex(where: test) }
        let recorded = first { $0 == "era" || $0 == "rec. era" }
        let released = first { $0 == "rel. era" }
        guard let era = released ?? recorded, let name = first({ $0 == "name" || $0 == "song name" }) else { return nil }
        return Columns(era: era, eraFallback: recorded ?? era, name: name,
                       notes: first { $0.hasPrefix("notes") },
                       length: first { $0.contains("length") },
                       date: first { $0 == "leak date" || $0 == "date" },
                       fileDate: first { $0 == "file date" },
                       preview: first { $0 == "first preview" },
                       ogLeak: first { $0 == "og file leak date" },
                       kind: first { $0 == "type" },
                       available: first { $0 == "available length" },
                       quality: first { $0 == "quality" },
                       link: first { $0.hasPrefix("link") || $0 == "main link" })
    }

    // The eras of a tab, in the order each era name first appears. `rows` come from CSVTable.parse.
    // Columns: the first row for which columns(fromHeader:) is non-nil, else Columns.standard. Headings: that row's
    // cells' first lines, trimmed, else standardHeadings; a missing or empty heading is "Column N" (N = column index + 1).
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
        let headerRow = rows.first { columns(fromHeader: $0) != nil }
        let cols = headerRow.flatMap { columns(fromHeader: $0) } ?? Columns.standard
        let headings = headerRow?.map { trimmedFirstLine($0) } ?? standardHeadings

        // A summary row waits here until the next new era takes it.
        struct Pending { var names: [String]; var story: String; var timeline: String; var counts: String }
        var pending: Pending?
        var eras: [TrackerEra] = []
        var indexByName: [String: Int] = [:]
        var songCounter = 0

        for row in rows {
            func cell(_ column: Int?) -> String {
                guard let column = column, column >= 0, column < row.count else { return "" }
                return row[column]
            }
            func trimmed(_ column: Int?) -> String { cell(column).trimmingCharacters(in: .whitespacesAndNewlines) }
            func noneIfEmptyOrNA(_ text: String) -> String? { (text.isEmpty || isNA(text)) ? nil : text }

            // 1. Summary row.
            let firstCell = trimmed(0)
            if isSummaryRow(firstCell) {
                let nameLines = cell(cols.name).components(separatedBy: .newlines).dropFirst()
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                var story = ""
                for index in 0..<row.count where index != 0 && index != cols.name && index != cols.notes {
                    let text = trimmed(index)
                    if text.count > story.count { story = text }
                }
                let countLines = firstCell.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                pending = Pending(names: nameLines, story: story, timeline: sheetValue(cell(cols.notes)),
                                  counts: countLines.joined(separator: ", "))
                continue
            }

            // 2. Era name.
            guard let eraName = [trimmed(cols.era), trimmed(cols.eraFallback)].first(where: { !$0.isEmpty }) else { continue }

            // 3. Rows that are not songs.
            if columns(fromHeader: row) != nil { continue }
            let title = trimmed(cols.name)
            if title.isEmpty { continue }
            if title.lowercased() == "name" && trimmed(cols.length).lowercased() == "track length" { continue }

            // 4. New era.
            if indexByName[eraName] == nil {
                let p = pending
                pending = nil
                eras.append(TrackerEra(name: eraName, subtitle: (p?.names ?? []).joined(separator: ", "),
                                       names: p?.names ?? [], story: p?.story ?? "", timeline: p?.timeline ?? "",
                                       counts: p?.counts ?? "", songs: []))
                indexByName[eraName] = eras.count - 1
            }

            // 5. The song.
            var link: String?
            for line in cell(cols.link).components(separatedBy: .newlines) {
                let text = line.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if text.hasPrefix("http") { link = text; break }
            }
            var cells: [TrackerCell] = []
            for index in 0..<row.count {
                let value = sheetValue(row[index])
                if value.isEmpty || isNA(value) { continue }
                let named = index < headings.count ? headings[index] : ""
                let heading = named.isEmpty ? "Column \(index + 1)" : named
                cells.append(TrackerCell(heading: heading, value: value))
            }
            let song = TrackerSong(
                title: title, displayTitle: cleanTitle(title), emoji: leadingEmoji(title),
                length: trimmed(cols.length).isEmpty ? nil : trimmed(cols.length),
                leakDate: noneIfEmptyOrNA(trimmed(cols.date)),
                kind: noneIfEmptyOrNA(trimmed(cols.kind)),
                tags: tags(kind: cell(cols.kind), available: cell(cols.available), quality: cell(cols.quality)),
                notes: sheetValue(cell(cols.notes)), link: link, playableLink: playableLink(cell(cols.link)),
                row: songCounter, cells: cells)
            songCounter += 1
            eras[indexByName[eraName]!].songs.append(song)
        }
        return eras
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
        cell.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " / ")
    }

    // Tags from the Type, Available Length and Quality cells, in that order.
    // Each cell is trimmed; empty and "N/A" (any case) are skipped. "CD Quality" (any case) becomes "CDQ".
    // In the Type cell, "OG File" (any case) becomes typePrefix + "OG File"; other cells keep their trimmed text.
    // A tag already in the list is not added again.
    // ("OG File", "OG File", "CD Quality") -> ["type:OG File", "OG File", "CDQ"].
    static func tags(kind: String, available: String, quality: String) -> [String] {
        var result: [String] = []
        func add(_ raw: String, isType: Bool) {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || isNA(text) { return }
            var tag = text
            if text.lowercased() == "cd quality" { tag = "CDQ" }
            else if isType && text.lowercased() == "og file" { tag = typePrefix + "OG File" }
            if !result.contains(tag) { result.append(tag) }
        }
        add(kind, isType: true)
        add(available, isType: false)
        add(quality, isType: false)
        return result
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
        var text = trimmedFirstLine(title)
        if let emoji = leadingEmoji(text), text.hasPrefix(emoji) {
            text = String(text.dropFirst(emoji.count)).trimmingCharacters(in: .whitespaces)
        }
        if let cut = text.range(of: "(prod.", options: .caseInsensitive) {
            text = String(text[text.startIndex..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if let dash = text.range(of: " - ") {
            let after = String(text[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !after.isEmpty { text = after }
        }
        while let last = text.last, last == " " || last == "-" || last == ":" { text.removeLast() }
        return text
    }

    // The emoji a title starts with: the first whitespace-separated word of the first line (leading spaces
    // skipped), if that word's first scalar is in U+1F000...U+1FAFF, U+2600...U+27FF or U+2B00...U+2BFF.
    // The whole word is returned ("⭐" for "⭐ Big Dog"; "🔥🔥" for "🔥🔥 Song"); "Song ⭐" -> nil.
    static func leadingEmoji(_ title: String) -> String? {
        let line = trimmedFirstLine(title)
        guard let word = line.split(whereSeparator: { $0.isWhitespace }).first,
              let scalar = word.unicodeScalars.first else { return nil }
        let v = scalar.value
        let isEmoji = (0x1F000...0x1FAFF).contains(v) || (0x2600...0x27FF).contains(v) || (0x2B00...0x2BFF).contains(v)
        return isEmoji ? String(word) : nil
    }

    // A direct download address from a link cell: the first line (trimmed, then '"' trimmed from both ends) that
    // either starts with "https://pillows.su/f/" — the rest with '/' trimmed from both ends is the id; an empty id
    // gives nothing for that line — giving "https://api.pillows.su/api/download/<id>", or already starts with
    // "https://api.pillows.su/api/download/" (returned as is). Nil when no line qualifies.
    static func playableLink(_ linkCell: String) -> String? {
        let apiPrefix = "https://api.pillows.su/api/download/"
        let pagePrefix = "https://pillows.su/f/"
        for line in linkCell.components(separatedBy: .newlines) {
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if text.hasPrefix(pagePrefix) {
                let id = String(text.dropFirst(pagePrefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !id.isEmpty { return apiPrefix + id }
            } else if text.hasPrefix(apiPrefix) {
                return text
            }
        }
        return nil
    }

    // The tabs of a sheet from its htmlview page. Repeatedly: find `items.push({name: "`; the name runs to the next
    // '"' and is unescapeScript'ed; then find `gid: "` after it and take the ASCII digits that follow.
    // Stop when either is missing. Skip an empty gid and a gid already listed.
    static func tabs(fromHTML html: String) -> [SheetTab] {
        var result: [SheetTab] = []
        var rest = html[...]
        while let start = rest.range(of: "items.push({name: \"") {
            let afterStart = rest[start.upperBound...]
            guard let nameEnd = afterStart.range(of: "\"") else { break }
            let name = unescapeScript(String(afterStart[afterStart.startIndex..<nameEnd.lowerBound]))
            let afterName = afterStart[nameEnd.upperBound...]
            guard let gidStart = afterName.range(of: "gid: \"") else { break }
            let afterGid = afterName[gidStart.upperBound...]
            let digits = afterGid.prefix(while: { $0.isASCII && $0.isNumber })
            let gid = String(digits)
            rest = afterGid[digits.endIndex...]
            if gid.isEmpty || result.contains(where: { $0.gid == gid }) { continue }
            result.append(SheetTab(name: name, gid: gid))
        }
        return result
    }

    // Undoes the page script's escapes: "\xHH" -> that byte as a character (Latin-1 range), "\<c>" -> c, a lone
    // trailing "\" is dropped. "Best Of \x26 More" -> "Best Of & More"; "a\/b" -> "a/b".
    static func unescapeScript(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        func hexValue(_ s: Unicode.Scalar) -> UInt32? {
            switch s.value {
            case 0x30...0x39: return s.value - 0x30
            case 0x41...0x46: return s.value - 0x41 + 10
            case 0x61...0x66: return s.value - 0x61 + 10
            default: return nil
            }
        }
        while i < scalars.count {
            let c = scalars[i]
            if c != "\\" { out.append(c); i += 1; continue }
            i += 1
            if i >= scalars.count { break }   // a lone trailing backslash is dropped
            let next = scalars[i]
            if next == "x", i + 2 < scalars.count, let hi = hexValue(scalars[i + 1]), let lo = hexValue(scalars[i + 2]),
               let value = Unicode.Scalar(hi * 16 + lo) {
                out.append(value)
                i += 3
            } else {
                out.append(next)
                i += 1
            }
        }
        return String(out)
    }

    // The sheet id in a pasted link, or the text itself if it already is an id. The text is trimmed first.
    // Link: the part after "/spreadsheets/d/" up to the next '/', '?' or '#'; "e" (a published link, which cannot
    // be exported) gives nil. Bare id: the trimmed text when it is 25+ characters of letters, digits, '-' and '_'.
    // Anything else -> nil.
    static func sheetID(fromLink text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let marker = t.range(of: "/spreadsheets/d/") {
            let id = String(t[marker.upperBound...].prefix(while: { $0 != "/" && $0 != "?" && $0 != "#" }))
            return (id.isEmpty || id == "e") ? nil : id
        }
        let allowed = t.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return (t.count >= 25 && allowed) ? t : nil
    }

    // The tab id in a pasted link: the ASCII digits right after the first "gid=" ("#gid=12", "?gid=12&x"), else nil.
    static func gid(fromLink text: String) -> String? {
        guard let marker = text.range(of: "gid=") else { return nil }
        let digits = String(text[marker.upperBound...].prefix(while: { $0.isASCII && $0.isNumber }))
        return digits.isEmpty ? nil : digits
    }

    // The sheet's name from its htmlview page: the text inside the first <title>...</title>, with &amp; &quot; &#39;
    // &lt; &gt; decoded, trimmed; then "- Google Drive" or "- Google Sheets" removed from its end and trimmed again.
    // Nil when missing or empty.
    // "<title>Yeat Trackër - Google Drive</title>" -> "Yeat Trackër".
    static func sheetTitle(fromHTML html: String) -> String? {
        guard let open = html.range(of: "<title>", options: .caseInsensitive),
              let close = html.range(of: "</title>", options: .caseInsensitive, range: open.upperBound..<html.endIndex)
        else { return nil }
        var title = String(html[open.upperBound..<close.lowerBound])
        for (entity, plain) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            title = title.replacingOccurrences(of: entity, with: plain)
        }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in ["- Google Drive", "- Google Sheets"] where title.hasSuffix(suffix) {
            title = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        return title.isEmpty ? nil : title
    }

    // The first line of a cell, trimmed.
    private static func trimmedFirstLine(_ cell: String) -> String {
        (cell.components(separatedBy: .newlines).first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // True for "N/A" in any case (the text should already be trimmed).
    private static func isNA(_ text: String) -> Bool { text.lowercased() == "n/a" }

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
