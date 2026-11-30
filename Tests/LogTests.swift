import XCTest
@testable import GufyPlayer

final class LogTests: XCTestCase {
    private func tempURL() -> URL {
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("gufy-test-\(UUID().uuidString).log")
    }

    func testAppendWritesLines() {
        let url = tempURL()
        let log = Log(fileURL: url)
        log.write("first")
        log.write("second")
        let text = log.readAll()
        XCTAssertTrue(text.contains("first"))
        XCTAssertTrue(text.contains("second"))
        XCTAssertEqual(text.split(separator: "\n").count, 2)
        try? FileManager.default.removeItem(at: url)
    }

    func testTrimsOldestHalf() {
        let url = tempURL()
        let log = Log(fileURL: url, maxBytes: 2000)
        for i in 0..<200 {
            log.write("line number \(i)")
        }
        let size = (try? Data(contentsOf: url).count) ?? 0
        XCTAssertLessThanOrEqual(size, 2000)
        let text = log.readAll()
        XCTAssertFalse(text.contains("line number 0\n"))
        XCTAssertTrue(text.contains("line number 199"))
        try? FileManager.default.removeItem(at: url)
    }
}
