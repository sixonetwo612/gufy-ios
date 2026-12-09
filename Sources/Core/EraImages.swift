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
        // TODO(B2)
        return [:]
    }

    // The contents of each `tag` element, in order: find "<" + tag followed by ' ', '>', '\n' or '\t' (so "td" does
    // not match "<tdx>"); the contents run from after the next '>' to the next "</" + tag + ">". Search goes on after
    // that closing tag. A missing '>' or closing tag ends the search.
    // blocks("<td a>1</td><tdx>2</tdx><td>3</td>", tag: "td") -> ["1", "3"].
    static func blocks(_ html: String, tag: String) -> [String] {
        // TODO(B2)
        return []
    }

    // A cell's text: "<br>", "<br/>" and "<br />" become "\n", other tags (from '<' to the next '>') are dropped,
    // then trimmed, then decodeEntities.
    // "<div>6 Total Full<br>6 OG Files</div>" -> "6 Total Full\n6 OG Files".
    static func cellText(_ cell: String) -> String {
        // TODO(B2)
        return cell
    }

    // &quot; &#39; &lt; &gt; then &amp; (last, so "&amp;lt;" -> "&lt;").
    static func decodeEntities(_ text: String) -> String {
        // TODO(B2)
        return text
    }
}
