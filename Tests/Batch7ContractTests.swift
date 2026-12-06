import XCTest
@testable import GufyPlayer

// Batch 7 contract rules outside ListeningFacts and SettingsBackup.
final class Batch7ContractTests: XCTestCase {
    private func play(_ time: Int, _ track: String) -> PlayRecord {
        PlayRecord(time: time, track: track, album: "a", artist: "r", seconds: 10)
    }

    func testArchiveRowsKeepTheirFirstPlay() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let merged = HistoryStore.merge(archive: HistoryArchive(), old: [play(500, "s1"), play(300, "s1"), play(400, "s2")],
                                        calendar: utc)
        XCTAssertEqual(merged.rows.first { $0.track == "s1" }?.first, 300)
        XCTAssertEqual(merged.rows.first { $0.track == "s2" }?.first, 400)
        let again = HistoryStore.merge(archive: merged, old: [play(200, "s2"), play(900, "s1")], calendar: utc)
        XCTAssertEqual(again.rows.first { $0.track == "s1" }?.first, 300)
        XCTAssertEqual(again.rows.first { $0.track == "s2" }?.first, 200)
    }

    func testAnUndatedRowStaysUndated() throws {
        // An archive written before batch 7 has no "first".
        let old = Data(#"{"rows":[{"track":"s1","album":"a","artist":"r","plays":2,"seconds":20}],"days":["1970-01-01"]}"#.utf8)
        let archive = try JSONDecoder().decode(HistoryArchive.self, from: old)
        XCTAssertNil(archive.rows[0].first)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let merged = HistoryStore.merge(archive: archive, old: [play(700, "s1")], calendar: utc)
        XCTAssertNil(merged.rows[0].first, "its real first play is older and unknown")
        XCTAssertEqual(merged.rows[0].plays, 3)
    }

    func testMobileDownloadQualityNeverGrowsADownload() {
        typealias M = MobileDownloadQuality
        XCTAssertEqual(M.effective(base: .original, mobile: .smaller, onMobileData: false), .original, "Wi-Fi: base")
        XCTAssertEqual(M.effective(base: .original, mobile: .same, onMobileData: true), .original)
        XCTAssertEqual(M.effective(base: .original, mobile: .high, onMobileData: true), .high)
        XCTAssertEqual(M.effective(base: .original, mobile: .smaller, onMobileData: true), .smaller)
        XCTAssertEqual(M.effective(base: .high, mobile: .high, onMobileData: true), .high)
        XCTAssertEqual(M.effective(base: .smaller, mobile: .high, onMobileData: true), .smaller)
        XCTAssertEqual(M.effective(base: .smaller, mobile: .same, onMobileData: true), .smaller)
        let suite = UserDefaults(suiteName: "gufy.tests.mobileQuality")!
        suite.removeObject(forKey: M.storageKey)
        XCTAssertEqual(M.saved(suite), .same)
        suite.set("smaller", forKey: M.storageKey)
        XCTAssertEqual(M.saved(suite), .smaller)
        suite.removeObject(forKey: M.storageKey)
    }
}
