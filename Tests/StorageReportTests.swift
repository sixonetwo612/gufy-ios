import XCTest
@testable import GufyPlayer

final class StorageReportTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("StorageReportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    func testMissingFolderIsZero() {
        XCTAssertEqual(StorageReport.bytes(at: root.appendingPathComponent("nope", isDirectory: true)), 0)
    }

    func testFolderSizeCountsFilesInsideSubfolders() throws {
        let sub = root.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(count: 5000).write(to: root.appendingPathComponent("one.bin"))
        try Data(count: 3000).write(to: sub.appendingPathComponent("two.bin"))
        // Allocated size is never smaller than what was written.
        XCTAssertGreaterThanOrEqual(StorageReport.bytes(at: root), 8000)
    }

    func testSingleFileSize() throws {
        let file = root.appendingPathComponent("x.bin")
        try Data(count: 1234).write(to: file)
        XCTAssertGreaterThanOrEqual(StorageReport.bytes(at: file), 1234)
    }

    func testEmptyRemovesItemsButKeepsFolderAndKeptNames() throws {
        try Data(count: 10).write(to: root.appendingPathComponent("gone.bin"))
        try Data(count: 10).write(to: root.appendingPathComponent("keep.bin"))
        let removed = StorageReport.empty(folder: root, keeping: ["keep.bin"])
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("gone.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("keep.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }

    func testEmptyWithOnlyDeletesJustTheAcceptedNames() throws {
        try Data(count: 10).write(to: root.appendingPathComponent("traits.json"))
        try Data(count: 10).write(to: root.appendingPathComponent("someone-elses.db"))
        let removed = StorageReport.empty(folder: root, only: StorageReport.isKnownOtherCacheItem)
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("traits.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("someone-elses.db").path))
    }

    func testOnlyGufysOwnNamesCountAsOther() {
        XCTAssertTrue(StorageReport.isKnownOtherCacheItem("autoeq-index.md"))
        XCTAssertTrue(StorageReport.isKnownOtherCacheItem("fake-motion-cover-ABC.part.mp4"))
        XCTAssertFalse(StorageReport.isKnownOtherCacheItem("tone.wav"))          // the sleep tone is always kept
        XCTAssertFalse(StorageReport.isKnownOtherCacheItem("com.example.cache"))
        XCTAssertFalse(StorageReport.isKnownOtherCacheItem("songs"))
        XCTAssertTrue(StorageReport.isKnownTempItem("gufy-share"))
        XCTAssertTrue(StorageReport.isKnownTempItem("wake-1234.caf"))
        XCTAssertFalse(StorageReport.isKnownTempItem("com.apple.something"))
        XCTAssertFalse(StorageReport.isKnownTempItem("StorageReportTests-1234"))
    }

    func testEmptySkipsFreshItemsWhenAsked() throws {
        try Data(count: 10).write(to: root.appendingPathComponent("new.bin"))
        XCTAssertEqual(StorageReport.empty(folder: root, skipNewerThan: 600), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("new.bin").path))
    }

    func testMeasureGivesOneItemPerKindInOrder() {
        XCTAssertEqual(StorageReport.measure().map { $0.kind }, StorageKind.allCases)
    }
}
