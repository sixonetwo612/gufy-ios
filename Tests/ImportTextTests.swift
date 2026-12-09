import XCTest
@testable import GufyPlayer

// Batch 9b, L1: pins ImportText. Skipped until L1 builds it.
final class ImportTextTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until L1") }

    func testStripListNumber() {
        XCTAssertEqual(ImportText.stripListNumber("1. Yeat - Cmon"), "Yeat - Cmon")
        XCTAssertEqual(ImportText.stripListNumber("02) Yeat – Get Busy"), "Yeat – Get Busy")
        XCTAssertEqual(ImportText.stripListNumber("2 Rich [V1]"), "2 Rich [V1]")
        XCTAssertEqual(ImportText.stripListNumber("  3.Song"), "Song")
        XCTAssertEqual(ImportText.stripListNumber("1999"), "1999")
    }

    func testSplitLine() {
        XCTAssertTrue(ImportText.splitLine("Yeat - Sorry Bout That")! == ("Yeat", "Sorry Bout That"))
        XCTAssertTrue(ImportText.splitLine("Drake — Passionfruit")! == ("Drake", "Passionfruit"))
        XCTAssertTrue(ImportText.splitLine("Drake – Passionfruit")! == ("Drake", "Passionfruit"))
        XCTAssertTrue(ImportText.splitLine("2 Rich [V1]")! == ("", "2 Rich [V1]"))
        XCTAssertTrue(ImportText.splitLine("Artist - Song - 2011 Remaster")! == ("Artist", "Song - 2011 Remaster"))
        XCTAssertTrue(ImportText.splitLine("A-ha - Take On Me")! == ("A-ha", "Take On Me"))
        XCTAssertTrue(ImportText.splitLine("1. Yeat - Cmon")! == ("Yeat", "Cmon"))
        XCTAssertNil(ImportText.splitLine("# x"))
        XCTAssertNil(ImportText.splitLine("   "))
    }

    func testSeconds() {
        XCTAssertEqual(ImportText.seconds("169000", headingSaysMs: false), 169)
        XCTAssertEqual(ImportText.seconds("169", headingSaysMs: false), 169)
        XCTAssertEqual(ImportText.seconds("169", headingSaysMs: true)!, 0.169, accuracy: 1e-9)
        XCTAssertEqual(ImportText.seconds("3:05", headingSaysMs: false), 185)
        XCTAssertEqual(ImportText.seconds("1:02:03", headingSaysMs: false), 3723)
        XCTAssertEqual(ImportText.seconds("2.5", headingSaysMs: false), 2.5)
        for bad in ["", "abc", "-5", "0"] { XCTAssertNil(ImportText.seconds(bad, headingSaysMs: false), bad) }
    }

    func testNames() {
        XCTAssertEqual(ImportText.names("Yeat, Drake"), ["Yeat", "Drake"])
        XCTAssertEqual(ImportText.names("Travis Scott feat. Drake"), ["Travis Scott", "Drake"])
        XCTAssertEqual(ImportText.names("Future & Metro Boomin"), ["Future", "Metro Boomin"])
        XCTAssertEqual(ImportText.names("Lil Uzi Vert x Playboi Carti"), ["Lil Uzi Vert", "Playboi Carti"])
        XCTAssertEqual(ImportText.names("Xzibit"), ["Xzibit"])
        XCTAssertEqual(ImportText.names("Ty Dolla $ign with Kanye"), ["Ty Dolla $ign", "Kanye"])
        XCTAssertEqual(ImportText.names("Earth, Wind & Fire"), ["Earth", "Wind", "Fire"])
        XCTAssertEqual(ImportText.names("A FT B / C"), ["A", "B", "C"])
        XCTAssertEqual(ImportText.names(""), [])
    }
}
