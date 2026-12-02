import XCTest
@testable import GufyPlayer

// Which cached voices to throw away (pure maths over name, size and date) and the file helpers.
final class VoiceStoreTests: XCTestCase {
    private let mb = 1_000_000
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(n) * 86_400) }

    func testUnderTheCapKeepsEverything() {
        let files = [VoiceEntry(name: "a.gvox", size: 100 * mb, date: day(1)),
                     VoiceEntry(name: "b.gvox", size: 200 * mb, date: day(2))]
        XCTAssertEqual(VoiceStore.namesToEvict(files), [])
    }

    func testOldestGoFirstUntilItFits() {
        let files = [VoiceEntry(name: "new.gvox", size: 100 * mb, date: day(30)),
                     VoiceEntry(name: "old.gvox", size: 100 * mb, date: day(1)),
                     VoiceEntry(name: "mid.gvox", size: 100 * mb, date: day(10)),
                     VoiceEntry(name: "mid2.gvox", size: 100 * mb, date: day(20))]
        // 400 MB, cap 300: only the oldest has to go.
        XCTAssertEqual(VoiceStore.namesToEvict(files), ["old.gvox"])
    }

    func testSeveralGoWhenNeeded() {
        let files = [VoiceEntry(name: "a.gvox", size: 150 * mb, date: day(1)),
                     VoiceEntry(name: "b.gvox", size: 150 * mb, date: day(2)),
                     VoiceEntry(name: "c.gvox", size: 150 * mb, date: day(3))]
        // 450 MB: a goes (300 left, fits).
        XCTAssertEqual(VoiceStore.namesToEvict(files), ["a.gvox"])
        XCTAssertEqual(VoiceStore.namesToEvict(files, cap: 150 * mb), ["a.gvox", "b.gvox"])
    }

    func testExactlyOnTheCapStays() {
        let files = [VoiceEntry(name: "a.gvox", size: 150 * mb, date: day(1)),
                     VoiceEntry(name: "b.gvox", size: 150 * mb, date: day(2))]
        XCTAssertEqual(VoiceStore.namesToEvict(files), [])
    }

    func testTheKeptFileIsNeverRemoved() {
        let files = [VoiceEntry(name: "old.gvox", size: 200 * mb, date: day(1)),
                     VoiceEntry(name: "new.gvox", size: 200 * mb, date: day(2))]
        XCTAssertEqual(VoiceStore.namesToEvict(files, keep: "old.gvox"), ["new.gvox"])
        let alone = [VoiceEntry(name: "big.gvox", size: 400 * mb, date: day(1))]
        XCTAssertEqual(VoiceStore.namesToEvict(alone, keep: "big.gvox"), [])
    }

    func testEqualDatesGoByName() {
        let files = [VoiceEntry(name: "b.gvox", size: 200 * mb, date: day(1)),
                     VoiceEntry(name: "a.gvox", size: 200 * mb, date: day(1))]
        XCTAssertEqual(VoiceStore.namesToEvict(files), ["a.gvox"])
    }

    func testOnlyHexNamesAreSafe() {
        XCTAssertTrue(VoiceStore.isSafe("0123abcdef"))
        XCTAssertFalse(VoiceStore.isSafe(""))
        XCTAssertFalse(VoiceStore.isSafe("../etc"))
        XCTAssertFalse(VoiceStore.isSafe("ab/cd"))
    }

    func testSaveLoadAndRemove() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voices-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = VoiceStore(folder: folder)
        XCTAssertNil(store.load(hash: "abc123"))
        store.save(Data([1, 2, 3]), hash: "abc123")
        XCTAssertEqual(store.load(hash: "abc123"), Data([1, 2, 3]))
        XCTAssertNil(store.url(for: "../x"))
        store.remove(hash: "abc123")
        XCTAssertNil(store.load(hash: "abc123"))
    }
}
