import XCTest
@testable import GufyPlayer

final class HistoryStoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private func play(_ time: Int, _ track: String = "1", seconds: Int = 60) -> PlayRecord {
        PlayRecord(time: time, track: track, album: "al", artist: "ar", seconds: seconds)
    }

    func testBatchesAreAppendedInOrder() async {
        let store = HistoryStore(folder: folder)
        await store.append([play(100), play(200)])
        await store.append([play(300)])
        await store.append([])
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot.records.map { $0.time }, [100, 200, 300])
        XCTAssertEqual(snapshot.archive.plays, 0)
    }

    func testAFreshFolderIsEmpty() async {
        let snapshot = await HistoryStore(folder: folder).snapshot()
        XCTAssertTrue(snapshot.records.isEmpty)
    }

    func testOldPlaysMoveIntoTheArchive() async {
        let store = HistoryStore(folder: folder)
        // now = 2024-01-10 12:00 UTC; two years back is long before 1_600_000_000 (2020-09-13).
        let now = Date(timeIntervalSince1970: 1_704_888_000)
        await store.append([play(1_600_000_000, "1", seconds: 40), play(1_600_000_100, "1", seconds: 50),
                            play(1_704_877_200, "2", seconds: 70)])
        await store.compact(now: now, calendar: utc)
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot.records.map { $0.track }, ["2"])
        XCTAssertEqual(snapshot.archive.rows, [.init(track: "1", album: "al", artist: "ar", plays: 2, seconds: 90, first: 1_600_000_000)])
        XCTAssertEqual(snapshot.archive.days, ["2020-09-13"])
    }

    func testCompactingWithNothingOldChangesNothing() async {
        let store = HistoryStore(folder: folder)
        let now = Date(timeIntervalSince1970: 1_704_888_000)
        await store.append([play(1_704_800_000), play(1_704_877_200)])
        await store.compact(now: now, calendar: utc)
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot.records.count, 2)
        XCTAssertTrue(snapshot.archive.rows.isEmpty)
    }

    func testMergeAddsToExistingRows() {
        let archive = HistoryArchive(rows: [.init(track: "1", album: "al", artist: "ar", plays: 3, seconds: 300)],
                                     days: ["2020-01-01"])
        let merged = HistoryStore.merge(archive: archive,
                                        old: [play(1_600_000_000, "1", seconds: 20), play(1_600_000_000, "9", seconds: 30)],
                                        calendar: utc)
        XCTAssertEqual(merged.rows.count, 2)
        XCTAssertEqual(merged.rows[0].plays, 4)
        XCTAssertEqual(merged.rows[0].seconds, 320)
        XCTAssertEqual(merged.rows[1].track, "9")
        XCTAssertEqual(merged.days, ["2020-01-01", "2020-09-13"])
    }
}
