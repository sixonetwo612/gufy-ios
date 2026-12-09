import XCTest
@testable import GufyPlayer

// Batch 9a, B2: pins EraImages (desktop era_images.rs). Skipped until B2 builds it.
final class EraImagesTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B2") }

    // Shaped like a tab's htmlview page: a "th" row number, then "td" cells.
    private let page = """
    <table class="waffle"><tbody>
    <tr style="height: 20px"><th id="0R0" class="row-headers-background">1</th><td class="s0">Era</td><td class="s0">Name</td></tr>
    <tr><th>2</th><td class="s1">6 Total Full<br>6 OG Files</td><td class="s2"><div style="width:100px"><img src="https://lh7-rt.googleusercontent.com/sheetsz/AAA?key=x&amp;y=1" style="width:inherit"></div></td><td>Write-up</td></tr>
    <tr><th>3</th><td class="s3">Lyfe</td><td>Grind</td></tr>
    <tr><th>4</th><td class="s3">Lyfe</td><td>Woah</td></tr>
    <tr><th>5</th><td>3 Snippets</td><td>x</td><td><img alt="" src="https://example.com/b.png"></td></tr>
    <tr><th>6</th><td>2 Alive</td><td>Song</td></tr>
    <tr><th>7</th><td>No Pic Era</td><td>Song</td></tr>
    <tr><th>8</th><td>4 Total Full<br>1 Snippets</td><td>no picture</td></tr>
    <tr><th>9</th><td>Bare Era</td><td>Song</td></tr>
    <tr><th>10</th></tr>
    </tbody></table>
    """

    func testImageURLs() {
        XCTAssertEqual(EraImages.imageURLs(fromHTML: page), [
            "Lyfe": "https://lh7-rt.googleusercontent.com/sheetsz/AAA?key=x&y=1",
            "2 Alive": "https://example.com/b.png",
        ])
        XCTAssertEqual(EraImages.imageURLs(fromHTML: ""), [:])
    }

    func testBlocks() {
        XCTAssertEqual(EraImages.blocks("<td a>1</td><tdx>2</tdx><td>3</td>", tag: "td"), ["1", "3"])
        XCTAssertEqual(EraImages.blocks("<td>\n1</td><td>open", tag: "td"), ["\n1"])
        XCTAssertEqual(EraImages.blocks("<tr\n class=x><td>a</td></tr>", tag: "tr"), ["<td>a</td>"])
    }

    func testCellText() {
        XCTAssertEqual(EraImages.cellText("<div>6 Total Full<br>6 OG Files</div>"), "6 Total Full\n6 OG Files")
        XCTAssertEqual(EraImages.cellText(" a<br/>b<br />c "), "a\nb\nc")
        XCTAssertEqual(EraImages.cellText("<span>Tom &amp; Jerry</span>"), "Tom & Jerry")
    }

    func testDecodeEntities() {
        XCTAssertEqual(EraImages.decodeEntities("&quot;a&#39;s&quot; &lt;b&gt; &amp;lt;"), "\"a's\" <b> &lt;")
    }
}
