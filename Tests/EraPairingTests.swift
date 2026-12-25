import XCTest
@testable import GufyPlayer

// Pins the pure parts of Settings > Looks > Looks per era (Sources/Core/EraPairing.swift).
final class EraPairingTests: XCTestCase {

    func testRowsMergeErasThatShareATitle() {
        let rows = EraPairing.rows(eras: [("Fake era", "a1"), ("Night Orchard", "a2"), ("fake ERA", "a3")],
                                   byEra: ["fake era": "chain"])
        XCTAssertEqual(rows, [
            EraPairingRow(key: "fake era", title: "Fake era", albumIDs: ["a1", "a3"], paired: .chain),
            EraPairingRow(key: "night orchard", title: "Night Orchard", albumIDs: ["a2"], paired: nil),
        ])
    }

    func testRowsSkipBlankTitlesAndUnknownLooks() {
        let rows = EraPairing.rows(eras: [("  ", "a1"), ("2093", "a2")], byEra: ["2093": "disco"])
        XCTAssertEqual(rows, [EraPairingRow(key: "2093", title: "2093", albumIDs: ["a2"], paired: nil)])
    }

    func testRowsKeepTheTitleButFoldTheKey() {
        let rows = EraPairing.rows(eras: [("AftërLyfe", "a1")], byEra: ["afterlyfe": "classic"])
        XCTAssertEqual(rows, [EraPairingRow(key: "afterlyfe", title: "AftërLyfe", albumIDs: ["a1"], paired: .classic)])
        XCTAssertEqual(EraPairing.rows(eras: [], byEra: ["x": "chain"]), [])
    }

    func testRowKeyMatchesWhatTheStoreSaves() {
        // The screen writes through LookStore.setSkin(_:forEra:) with the title; SkinChoice must find it by key.
        let row = EraPairing.rows(eras: [("  Glass Côast ", "a1")], byEra: [:])[0]
        XCTAssertEqual(row.key, SkinChoice.eraKey("Glass Côast"))
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: [row.key: "chain"], era: row.title), .chain)
    }

    func testPickerGroupsWithFullArt() {
        let g = EraPairing.pickerGroups(art: EraArtAvailability(scene: true, figure: true, logo: true, pendant: true))
        XCTAssertEqual(g.fits, LookSkin.allCases)
        XCTAssertEqual(g.others, [])
    }

    func testPickerGroupsWithPendantOnly() {
        let g = EraPairing.pickerGroups(art: EraArtAvailability(pendant: true))
        XCTAssertEqual(g.fits, [.classic, .chain, .wheel, .contactSheet, .time, .pocket, .halo])
        XCTAssertEqual(g.others, [.sandwich, .jewelCase, .titleCard, .lineup, .roster, .xray, .stencil])
    }

    func testPickerGroupsWithNoArt() {
        let g = EraPairing.pickerGroups(art: EraArtAvailability())
        XCTAssertEqual(g.fits, [.classic, .contactSheet, .time, .pocket, .halo])
        XCTAssertEqual(g.others.count, 9)
        XCTAssertEqual(Set(g.fits + g.others), Set(LookSkin.allCases))
    }

    func testSummary() {
        XCTAssertEqual(EraPairing.summary(pairedCount: 0), "None paired")
        XCTAssertEqual(EraPairing.summary(pairedCount: 1), "1 era")
        XCTAssertEqual(EraPairing.summary(pairedCount: 3), "3 eras")
    }

    func testPickingALookTurnsFollowingOn() {
        XCTAssertEqual(EraPairing.pick(.chain, followOn: false).turnFollowOn, true)
        XCTAssertEqual(EraPairing.pick(.chain, followOn: true).turnFollowOn, false)
        XCTAssertEqual(EraPairing.pick(nil, followOn: false).turnFollowOn, false)
        XCTAssertEqual(EraPairing.pick(.chain, followOn: false).skin, .chain)
        XCTAssertNil(EraPairing.pick(nil, followOn: true).skin)
    }

    func testIds() {
        XCTAssertEqual(EraPairingIDs.row("fake era"), "eraLook.fake era")
        XCTAssertEqual(EraPairingIDs.pick(.jewelCase), "eraPick.case")
    }
}
