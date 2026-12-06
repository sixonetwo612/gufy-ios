import XCTest
@testable import GufyPlayer

// The Settings search: which settings a typed word finds.
final class SettingsIndexTests: XCTestCase {
    private func titles(_ text: String) -> [String] {
        return SettingsIndex.search(text).map { $0.title }
    }

    func testLyrFindsBothLyricSettings() {
        let found = titles("lyr")
        XCTAssertTrue(found.contains("Find lyrics online"))
        XCTAssertTrue(found.contains("Lyric line under the song"))
    }

    func testBatteryFindsVisualizerQuality() {
        let found = SettingsIndex.search("battery")
        XCTAssertTrue(found.contains(where: { $0.id == "viz.quality" && $0.section == "Full-screen visualizer" }))
    }

    func testNonsenseFindsNothing() {
        XCTAssertTrue(SettingsIndex.search("zzz").isEmpty)
    }

    func testEveryTypedWordMustMatchAndCaseIsIgnored() {
        XCTAssertEqual(titles("MOVING cov"), ["Moving covers"])
    }

    func testAccentsAreIgnored() {
        XCTAssertEqual(titles("équalizer"), ["Equalizer"])
    }

    func testBlankSearchGivesFullList() {
        XCTAssertEqual(SettingsIndex.search("").count, SettingsIndex.all.count)
        XCTAssertEqual(SettingsIndex.search("   ").count, SettingsIndex.all.count)
    }

    func testTitleMatchesComeFirst() {
        // "Wake-up alarm" has the word "alarm" in its title; "Alarm" is only a section for it.
        // "Quality" in the title beats the settings that only have it as an extra word.
        let found = SettingsIndex.search("quality")
        XCTAssertEqual(Array(found.prefix(4)).map { $0.title },
                       ["Streaming quality", "Download quality", "Download quality on mobile data", "Quality"])
    }

    func testIdsAreUnique() {
        let ids = SettingsIndex.all.map { $0.id }
        XCTAssertEqual(Set(ids).count, ids.count)
    }
}
