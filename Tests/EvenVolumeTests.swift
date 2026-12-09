import XCTest
@testable import GufyPlayer

// Batch 8: tests for EvenVolume (filled by the local worker from the examples in its doc comments).
final class EvenVolumeTests: XCTestCase {
    // gainDB examples (target -14, the default)
    func testGainDB_lufs14() { XCTAssertEqual(EvenVolume.gainDB(lufs: -14), 0) }
    func testGainDB_lufs20() { XCTAssertEqual(EvenVolume.gainDB(lufs: -20), 6) }
    func testGainDB_lufs30_clamped() { XCTAssertEqual(EvenVolume.gainDB(lufs: -30), 6) }
    func testGainDB_lufs8() { XCTAssertEqual(EvenVolume.gainDB(lufs: -8), -6) }
    func testGainDB_lufs0_clamped() { XCTAssertEqual(EvenVolume.gainDB(lufs: 0), -12) }
    func testGainDB_nil() { XCTAssertEqual(EvenVolume.gainDB(lufs: nil), 0) }
    func testGainDB_customTarget() { XCTAssertEqual(EvenVolume.gainDB(lufs: -10, target: -16), -6) }

    // factor examples
    func testFactor_zero() { XCTAssertEqual(EvenVolume.factor(db: 0), 1, accuracy: 0.001) }
    func testFactor_plus6() { XCTAssertEqual(EvenVolume.factor(db: 6), 1.9953, accuracy: 0.001) }
    func testFactor_minus6() { XCTAssertEqual(EvenVolume.factor(db: -6), 0.5012, accuracy: 0.001) }
    func testFactor_minus12() { XCTAssertEqual(EvenVolume.factor(db: -12), 0.2512, accuracy: 0.001) }
}
