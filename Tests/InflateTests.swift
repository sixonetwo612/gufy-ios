import XCTest
@testable import GufyPlayer

final class InflateTests: XCTestCase {
    private func hex(_ s: String) -> Data {
        var bytes: [UInt8] = []
        var index = s.startIndex
        while index < s.endIndex {
            let next = s.index(index, offsetBy: 2)
            bytes.append(UInt8(s[index..<next], radix: 16)!)
            index = next
        }
        return Data(bytes)
    }

    // Made with Python's gzip module (mtime 0). Level 0: one stored block holding bytes 0...39.
    private let storedGzip = "1f8b0800000000000403012800d7ff000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20212223242526273c2ea60d28000000"
    // Level 9, 355 bytes of varied text: a dynamic Huffman block (BTYPE 2).
    private let dynamicGzip = "1f8b08000000000002032d90c972c23010447fa573a75cd9d71359c90e81ac3719c9b240966cc9b66c7d7dc6c071aaa7bbdfcc2217a81ab55c2375361864b6c3aa294a0fdb0a879a64cd620f6e658229a3bda2474a4b41d53932d50a92a230d0aa6aac23aff47b98d8805674ca48ddefe239cb6a44913ae6370509e665ae4c079b21d54370d53057c711a95c8aa1a6b521c1b860719b938900aefcd21254d5088fd2d956714186b52024e1af36bc1b289ac945949139be6ddc82e83ec1fec1e1d1f1c9e9d9f90558bae42293b95aad75616c59395f376de8fa88f1f5cdedddfdc3e4f1e9f9e5f5ed7d3afb982f3ebfbe7f7eff466092297389c0f4409c320ed317653ea2ffb9ddc12b25fdf084e41ff4ea8d6f63010000"
    private let dynamicText = "The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs! How vexingly quick daft zebras jump. Sphinx of black quartz, judge my vow. Amazingly few discotheques provide jukeboxes; the five boxing wizards jump quickly. 0123456789 abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ, again: waltz, bad nymph, for quick jigs vex."
    // "ab" repeated 100 times, level 9: a fixed Huffman block with an overlapping copy.
    private let overlapGzip = "1f8b08000000000002034b4c4a1c161000f42dba82c8000000"
    // Empty input, gzipped.
    private let emptyGzip = "1f8b080000000000020303000000000000000000"

    func testStoredBlock() throws {
        let out = try Gzip.inflate(hex(storedGzip))
        XCTAssertEqual([UInt8](out), Array(0..<40))
    }

    func testStoredBlockRaw() throws {
        // Skip the 10-byte header and 8-byte trailer to get the raw deflate data.
        let all = [UInt8](hex(storedGzip))
        let body = Array(all[10..<(all.count - 8)])
        XCTAssertEqual(try Inflate.raw(body, expectedSize: 40), Array(0..<40))
    }

    func testDynamicHuffman() throws {
        let out = try Gzip.inflate(hex(dynamicGzip))
        XCTAssertEqual(out.count, 355)
        XCTAssertEqual(String(decoding: out, as: UTF8.self), dynamicText)
    }

    func testOverlappingCopy() throws {
        let out = try Gzip.inflate(hex(overlapGzip))
        XCTAssertEqual([UInt8](out), [UInt8](String(repeating: "ab", count: 100).utf8))
    }

    func testEmptyInput() throws {
        XCTAssertEqual(try Gzip.inflate(hex(emptyGzip)).count, 0)
    }

    func testTruncatedStreamThrows() {
        // Cut 40 bytes out of the end: the deflate data and the trailer are incomplete.
        let cut = Data(hex(dynamicGzip).dropLast(40))
        XCTAssertThrowsError(try Gzip.inflate(cut)) { error in
            XCTAssertEqual(error as? AutoMixWireError, .badGzip)
        }
    }

    func testTruncatedRawThrows() {
        let all = [UInt8](hex(dynamicGzip))
        let body = Array(all[10..<(all.count - 48)])
        XCTAssertThrowsError(try Inflate.raw(body, expectedSize: 355))
    }

    func testBadCrcThrows() {
        var bytes = [UInt8](hex(dynamicGzip))
        bytes[bytes.count - 8] ^= 0x01
        XCTAssertThrowsError(try Gzip.inflate(Data(bytes))) { error in
            XCTAssertEqual(error as? AutoMixWireError, .badGzip)
        }
    }

    func testWrongSizeThrows() {
        var bytes = [UInt8](hex(dynamicGzip))
        bytes[bytes.count - 4] ^= 0x01
        XCTAssertThrowsError(try Gzip.inflate(Data(bytes))) { error in
            XCTAssertEqual(error as? AutoMixWireError, .badGzip)
        }
    }

    func testStoredLengthMismatchThrows() {
        // A stored block whose NLEN is not the complement of LEN.
        let body: [UInt8] = [0x01, 0x03, 0x00, 0x00, 0x00, 0x61, 0x62, 0x63]
        XCTAssertThrowsError(try Inflate.raw(body, expectedSize: 3)) { error in
            XCTAssertEqual(error as? InflateError, .badStored)
        }
    }

    func testOutputOverTheLimitThrows() {
        let all = [UInt8](hex(storedGzip))
        let body = Array(all[10..<(all.count - 8)])
        XCTAssertThrowsError(try Inflate.raw(body, expectedSize: 10)) { error in
            XCTAssertEqual(error as? InflateError, .tooBig)
        }
    }

    func testCrc32OfCheckString() {
        XCTAssertEqual(CRC32.checksum([UInt8]("123456789".utf8)), 0xCBF4_3926)
    }
}
