import XCTest
@testable import GufyPlayer

final class EvenVolumeWiringTests: XCTestCase {
    func testOptionOffIsAlwaysZeroAndNoFrom() {
        let r = EvenVolumePlan.levels(optionOn: false, lufs: -20, previousLufs: -10, continuesPrevious: true)
        XCTAssertEqual(r.db, 0)
        XCTAssertNil(r.fromDB)
    }

    func testBlendGetsBothLevels() {
        let r = EvenVolumePlan.levels(optionOn: true, lufs: -20, previousLufs: -10, continuesPrevious: true)
        XCTAssertEqual(r.db, 6, accuracy: 0.0001)
        XCTAssertEqual(r.fromDB ?? 99, -4, accuracy: 0.0001)
    }

    func testNonBlendHasNoFrom() {
        let r = EvenVolumePlan.levels(optionOn: true, lufs: -20, previousLufs: -10, continuesPrevious: false)
        XCTAssertEqual(r.db, 6, accuracy: 0.0001)
        XCTAssertNil(r.fromDB)
    }

    func testUnmeasuredSongsAreZero() {
        let a = EvenVolumePlan.levels(optionOn: true, lufs: nil, previousLufs: -10, continuesPrevious: true)
        XCTAssertEqual(a.db, 0)
        XCTAssertEqual(a.fromDB ?? 99, -4, accuracy: 0.0001)
        let b = EvenVolumePlan.levels(optionOn: true, lufs: -20, previousLufs: nil, continuesPrevious: true)
        XCTAssertEqual(b.fromDB, 0)
    }
}
