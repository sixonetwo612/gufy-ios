import XCTest
@testable import GufyPlayer

// MaskStore: the mask cache, with the masks kept with downloaded songs as a second place to look.
final class MaskStoreTests: XCTestCase {
    private var root: URL!
    private var cache: URL!
    private var kept: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("mask-\(UUID().uuidString)", isDirectory: true)
        cache = root.appendingPathComponent("cache", isDirectory: true)
        kept = root.appendingPathComponent("kept", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testFindsAFileInTheDownloadsFolderWhenTheCacheLacksIt() throws {
        try Data("kept".utf8).write(to: kept.appendingPathComponent("abc-44100.gmb"))
        let store = MaskStore(folder: cache, downloadedFolder: kept)
        XCTAssertTrue(store.has(hash: "abc", rate: 44100))
        XCTAssertEqual(store.load(hash: "abc", rate: 44100), Data("kept".utf8))
        XCTAssertFalse(store.has(hash: "abc", rate: 48000))
        XCTAssertNil(store.load(hash: "abc", rate: 48000))
    }

    func testWithoutADownloadsFolderOnlyTheCacheCounts() throws {
        try Data("kept".utf8).write(to: kept.appendingPathComponent("abc-44100.gmb"))
        XCTAssertFalse(MaskStore(folder: cache).has(hash: "abc", rate: 44100))
    }

    func testClearAllLeavesTheDownloadsFolderAlone() throws {
        try Data("kept".utf8).write(to: kept.appendingPathComponent("abc-44100.gmb"))
        let store = MaskStore(folder: cache, downloadedFolder: kept)
        store.save(Data("cached".utf8), hash: "def", rate: 44100)
        XCTAssertTrue(store.has(hash: "def", rate: 44100))
        store.clearAll()
        XCTAssertFalse(store.has(hash: "def", rate: 44100))
        XCTAssertTrue(store.has(hash: "abc", rate: 44100))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.appendingPathComponent("abc-44100.gmb").path))
    }
}
