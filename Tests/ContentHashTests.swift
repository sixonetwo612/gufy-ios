import XCTest
@testable import GufyPlayer

final class ContentHashTests: XCTestCase {
    private func pattern(_ count: Int, _ mul: Int, _ add: Int) -> Data {
        return Data((0..<count).map { UInt8(($0 * mul + add) % 256) })
    }

    private func tempFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hash-\(UUID().uuidString).bin")
        try data.write(to: url)
        return url
    }

    func testEmptyHash() {
        XCTAssertEqual(ContentHash.of(Data()), "ef46db3751d8e999897274827631d5b3")
    }

    func testAbcHash() {
        XCTAssertEqual(ContentHash.of(Data("abc".utf8)), "44bc2cf5ad7709993c91644f8de65343")
    }

    func testThirtyOneByteHash() {
        XCTAssertEqual(ContentHash.of(Data("0123456789abcdefghijklmnopqrstu".utf8)),
                       "80adfc1d42020f39066d89c8a1a6a519")
    }

    func testThousandByteHash() {
        XCTAssertEqual(ContentHash.of(pattern(1000, 7, 3)), "5f235fa033f1a3fb0d202ba1065dc62c")
    }

    func testHundredThousandByteHash() {
        XCTAssertEqual(ContentHash.of(pattern(100_000, 13, 5)), "35198b2921179eecb6f9233532d2d807")
    }

    func testFileHashOfAnEmptyFile() throws {
        let url = try tempFile(Data())
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try ContentHash.ofFile(at: url), "ef46db3751d8e999897274827631d5b3")
    }

    func testFileHashMatchesTheHundredThousandByteValue() throws {
        let url = try tempFile(pattern(100_000, 13, 5))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try ContentHash.ofFile(at: url), "35198b2921179eecb6f9233532d2d807")
    }

    func testFileHashOfABigFileMatchesTheInMemoryHash() throws {
        let data = pattern(2_500_003, 31, 7)
        let url = try tempFile(data)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try ContentHash.ofFile(at: url), ContentHash.of(data))
    }

    func testMissingFileThrows() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString).bin")
        XCTAssertThrowsError(try ContentHash.ofFile(at: url))
    }
}
