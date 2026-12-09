import Foundation

// Batch 9a (B2): the picture of each era, read from one tab's htmlview page (TrackerParse.tabPageURL)
// (desktop: secret_player/src/era_images.rs). Pure functions. Pinned by Tests/EraImagesTests.swift.
// In the sheet, an era's summary row (its first cell is counts, see TrackerParse.isSummaryRow) holds the era's
// picture; the rows after it carry the era's name in their first cell.
enum EraImages {
    // Era name -> picture address. For each "tr" block of the page (blocks(html, tag: "tr")), in order:
    //  - cells = blocks(row, tag: "td") (the row-number cell is a "th" and is not among them); first = cellText(cells[0]);
    //    a row with no cells is skipped.
    //  - If TrackerParse.isSummaryRow(first): pending = the picture of the row: in the first cell (in order) that
    //    contains "<img", the text after the first `src="` after that "<img", up to the next '"', decodeEntities'ed;
    //    nil when there is none or it is empty. (A summary row without a picture clears pending.)
    //  - Else, if first is not empty and pending is set: the map gets first -> pending unless it already has first,
    //    and pending is cleared (so a later era without a summary row gets no picture).
    static func imageURLs(fromHTML html: String) -> [String: String] {
        var result: [String: String] = [:]
        var pending: String? = nil
        for row in blocks(html, tag: "tr") {
            let cells = blocks(row, tag: "td")
            guard !cells.isEmpty else { continue }
            let first = cellText(cells[0])
            if TrackerParse.isSummaryRow(first) {
                pending = pictureURL(inCells: cells)
            } else if !first.isEmpty, let picture = pending {
                if result[first] == nil { result[first] = picture }
                pending = nil
            }
        }
        return result
    }

    // The picture address in the first cell that holds an image, or nil.
    private static func pictureURL(inCells cells: [String]) -> String? {
        guard let cell = cells.first(where: { $0.contains("<img") }),
              let img = cell.range(of: "<img"),
              let src = cell.range(of: "src=\"", range: img.upperBound..<cell.endIndex),
              let end = cell.range(of: "\"", range: src.upperBound..<cell.endIndex) else { return nil }
        let url = decodeEntities(String(cell[src.upperBound..<end.lowerBound]))
        return url.isEmpty ? nil : url
    }

    // The contents of each `tag` element, in order: find "<" + tag followed by ' ', '>', '\n' or '\t' (so "td" does
    // not match "<tdx>"); the contents run from after the next '>' to the next "</" + tag + ">". Search goes on after
    // that closing tag. A missing '>' or closing tag ends the search.
    // blocks("<td a>1</td><tdx>2</tdx><td>3</td>", tag: "td") -> ["1", "3"].
    static func blocks(_ html: String, tag: String) -> [String] {
        var result: [String] = []
        let open = "<" + tag
        let close = "</" + tag + ">"
        var pos = html.startIndex
        while let found = html.range(of: open, range: pos..<html.endIndex) {
            // The tag name must be followed by a space, '>', newline or tab.
            guard found.upperBound < html.endIndex,
                  [" ", ">", "\n", "\t"].contains(html[found.upperBound]) else {
                pos = found.upperBound
                continue
            }
            guard let gt = html.range(of: ">", range: found.upperBound..<html.endIndex),
                  let end = html.range(of: close, range: gt.upperBound..<html.endIndex) else { break }
            result.append(String(html[gt.upperBound..<end.lowerBound]))
            pos = end.upperBound
        }
        return result
    }

    // A cell's text: "<br>", "<br/>" and "<br />" become "\n", other tags (from '<' to the next '>') are dropped,
    // then trimmed, then decodeEntities.
    // "<div>6 Total Full<br>6 OG Files</div>" -> "6 Total Full\n6 OG Files".
    static func cellText(_ cell: String) -> String {
        var text = cell
        for br in ["<br />", "<br/>", "<br>"] {
            text = text.replacingOccurrences(of: br, with: "\n")
        }
        // Drop every other tag.
        var out = ""
        var inTag = false
        for ch in text {
            if inTag {
                if ch == ">" { inTag = false }
            } else if ch == "<" {
                inTag = true
            } else {
                out.append(ch)
            }
        }
        return decodeEntities(out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // &quot; &#39; &lt; &gt; then &amp; (last, so "&amp;lt;" -> "&lt;").
    static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
