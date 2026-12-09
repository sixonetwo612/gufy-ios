import XCTest
@testable import GufyPlayer

// Batch 9b, B2: pins HistoryStore.addImported / removeImported (rules in HistoryStore.swift). Skipped until B2.
final class HistoryStoreImportTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B2") }

    private let day = 86_400
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hist-import-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func own(_ time: Int, _ track: String, _ seconds: Int = 60) -> PlayRecord {
        PlayRecord(time: time, track: track, album: "a" + track, artist: "Own", seconds: seconds)
    }

    private func imported(_ time: Int, _ track: String, _ seconds: Int = 100) -> PlayRecord {
        PlayRecord(time: time, track: track, album: "a" + track, artist: "Imp", seconds: seconds, imported: true)
    }

    func testAddKeepsTimeOrderArchivesOldAndRemoveUndoesAll() async throws {
        let now = Date(timeIntervalSince1970: TimeInterval(800 * day))   // cutoff = day 70
        let own1 = own(100 * day, "o"), own2 = own(101 * day, "o")
        let store = HistoryStore(folder: folder())
        await store.append([own(5 * day + 50, "o2", 30), own1, own2])
        await store.addImported([imported(5 * day + 10, "i"), imported(6 * day, "i"), imported(100 * day, "i")],
                          now: now, calendar: utc)

        var snap = await store.snapshot()
        XCTAssertEqual(snap.records, [own1, imported(100 * day, "i"), own2])
        let row = try XCTUnwrap(snap.archive.rows.first { $0.track == "i" })
        XCTAssertEqual(row.plays, 2)
        XCTAssertEqual(row.seconds, 200)
        XCTAssertEqual(row.importedPlays, 2)
        XCTAssertEqual(row.importedSeconds, 200)
        let ownRow = try XCTUnwrap(snap.archive.rows.first { $0.track == "o2" })
        XCTAssertEqual(ownRow.importedPlays ?? 0, 0)
        XCTAssertEqual(snap.archive.days, ["1970-01-06", "1970-01-07"])
        XCTAssertEqual(snap.archive.importedDays, ["1970-01-07"])   // 01-06 also has an own play

        let removed = await store.removeImported()
        XCTAssertEqual(removed, 3)
        snap = await store.snapshot()
        XCTAssertEqual(snap.records, [own1, own2])
        XCTAssertEqual(snap.archive.rows.map(\.track), ["o2"])
        XCTAssertEqual(snap.archive.days, ["1970-01-06"])
        XCTAssertTrue((snap.archive.importedDays ?? []).isEmpty)
    }

    func testOwnLinesAreWrittenBackByteForByte() async throws {
        let now = Date(timeIntervalSince1970: TimeInterval(200 * day))
        let ownPlays = [own(100 * day, "o"), own(150 * day, "p", 61)]
        let a = folder(), b = folder()
        let store = HistoryStore(folder: a)
        await store.append(ownPlays)
        await store.addImported([imported(120 * day, "i"), imported(90 * day, "j")], now: now, calendar: utc)
        _ = await store.removeImported()
        let reference = HistoryStore(folder: b)
        await reference.append(ownPlays)
        XCTAssertEqual(try Data(contentsOf: a.appendingPathComponent("history.jsonl")),
                       try Data(contentsOf: b.appendingPathComponent("history.jsonl")))
    }

    func testImportIntoEmptyHistory() async {
        let store = HistoryStore(folder: folder())
        await store.addImported([imported(10 * day, "i"), imported(20 * day, "i")],
                          now: Date(timeIntervalSince1970: TimeInterval(30 * day)), calendar: utc)
        let times = await store.snapshot().records.map(\.time)
        XCTAssertEqual(times, [10 * day, 20 * day])
    }
}
