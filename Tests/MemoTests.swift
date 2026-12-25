import XCTest
@testable import GufyPlayer

@MainActor
final class MemoTests: XCTestCase {
    func testMakeRunsOncePerKey() {
        let memo = Memo<Int, String>()
        var runs = 0
        func get(_ key: Int) -> String {
            memo.value(for: key) { runs += 1; return "v\(key)" }
        }
        XCTAssertEqual(get(1), "v1")
        XCTAssertEqual(get(1), "v1")
        XCTAssertEqual(runs, 1)
        XCTAssertEqual(get(2), "v2")
        XCTAssertEqual(get(2), "v2")
        XCTAssertEqual(runs, 2)
        XCTAssertEqual(get(1), "v1")    // only the last key is kept
        XCTAssertEqual(runs, 3)
    }
}
