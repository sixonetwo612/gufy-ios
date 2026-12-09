import XCTest
@testable import GufyPlayer

final class SheetGlowMakerTests: XCTestCase {
    func testMakesSavesAndReadsBack() {
        let caches = FileManager.default.temporaryDirectory.appendingPathComponent("glow-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: caches) }
        let made = SheetGlowMaker.frames(sheetID: "sheet/1", artist: "Test Artist", pixels: 64, full: true, caches: caches)
        XCTAssertEqual(made.count, SheetGlowMath.frameCount)
        let file = SheetGlowMaker.file(for: "sheet/1", in: caches)
        XCTAssertEqual(file.lastPathComponent, "sheet_1.gif")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let again = SheetGlowMaker.frames(sheetID: "sheet/1", artist: "Test Artist", pixels: 64, full: true, caches: caches)
        XCTAssertEqual(again.count, SheetGlowMath.frameCount)
        XCTAssertEqual(SheetGlowMaker.frames(sheetID: "sheet/1", artist: "Test Artist", pixels: 64, full: false, caches: caches).count, 1)
    }

    func testStillOnlyMakesOneAndSavesNothing() {
        let caches = FileManager.default.temporaryDirectory.appendingPathComponent("glow-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: caches) }
        XCTAssertEqual(SheetGlowMaker.frames(sheetID: "x", artist: "A", pixels: 64, full: false, caches: caches).count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: SheetGlowMaker.file(for: "x", in: caches).path))
    }
}
