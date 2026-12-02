import XCTest
@testable import GufyPlayer

// MaskFile: hand-built GMB1 data with tiny fake numbers (each block is a raw-block zstd frame).
final class MaskFileTests: XCTestCase {
    private func le32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }
    private func le64(_ v: Int) -> [UInt8] { (0..<8).map { UInt8((v >> (8 * $0)) & 0xFF) } }

    // A zstd frame holding `content` in one raw block (no window needed, no size field).
    private func rawFrame(_ content: [UInt8]) -> [UInt8] {
        let header = (content.count << 3) | 1  // last block, type 0 = raw
        return [0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00,
                UInt8(header & 0xFF), UInt8((header >> 8) & 0xFF), UInt8((header >> 16) & 0xFF)] + content
    }

    private let bins = 5

    // The unpacked bytes of a block starting at `first` with `count` slices.
    private func plain(first: Int, count: Int) -> [UInt8] {
        var out: [UInt8] = []
        for s in first..<(first + count) { for k in 0..<bins { out.append(UInt8(10 * s + k)) } }
        for s in first..<(first + count) { for k in 0..<bins { out.append(UInt8(100 + 10 * s + k)) } }
        for _ in first..<(first + count) { for k in 0..<bins { out.append(UInt8(200 + k)) } }
        for bus in 0..<4 {
            for s in first..<(first + count) {
                let value = Float(s) + 0.5 + Float(bus * 1000)
                out += le32(Int(value.bitPattern))
            }
        }
        return out
    }

    private func build(magic: [UInt8] = [0x47, 0x4D, 0x42, 0x31], lastBlockPlain: [UInt8]? = nil) -> Data {
        let b0 = rawFrame(plain(first: 0, count: 3))
        let b1 = rawFrame(lastBlockPlain ?? plain(first: 3, count: 2))
        var d = magic
        for v in [1, 44100, 8, 2, 5] { d += le32(v) }
        d += le64(1000)
        d += le32(500) + le32(3) + le32(2)
        d += le32(0) + le32(3) + le32(b0.count)
        d += le32(3) + le32(2) + le32(b1.count)
        return Data(d + b0 + b1)
    }

    func testHeaderAndBlocksParse() throws {
        let f = try MaskFile(data: build())
        XCTAssertEqual(f.version, 1)
        XCTAssertEqual(f.rate, 44100)
        XCTAssertEqual(f.size, 8)
        XCTAssertEqual(f.hop, 2)
        XCTAssertEqual(f.bins, 5)
        XCTAssertEqual(f.frames, 1000)
        XCTAssertEqual(f.totalSlices, 500)
        XCTAssertEqual(f.blockSlices, 3)
        XCTAssertEqual(f.blocks.count, 2)
        XCTAssertEqual(f.blocks[0].firstSlice, 0)
        XCTAssertEqual(f.blocks[0].sliceCount, 3)
        XCTAssertEqual(f.blocks[1].firstSlice, 3)
        XCTAssertEqual(f.blocks[1].sliceCount, 2)
    }

    func testBlockIndexForSlice() throws {
        let f = try MaskFile(data: build())
        XCTAssertEqual(f.blockIndex(forSlice: 0), 0)
        XCTAssertEqual(f.blockIndex(forSlice: 2), 0)
        XCTAssertEqual(f.blockIndex(forSlice: 3), 1)
        XCTAssertEqual(f.blockIndex(forSlice: 4), 1)
        XCTAssertNil(f.blockIndex(forSlice: 5))
        XCTAssertNil(f.blockIndex(forSlice: -1))
    }

    func testDecodeBlockInterleavesPlanes() throws {
        let f = try MaskFile(data: build())
        let b = try f.decodeBlock(1)
        XCTAssertEqual(b.firstSlice, 3)
        XCTAssertEqual(b.sliceCount, 2)
        XCTAssertEqual(b.bins, 5)
        XCTAssertEqual(b.rows.count, 2 * 5 * 3)
        for i in 0..<2 {
            let s = 3 + i
            for k in 0..<5 {
                let at = (i * 5 + k) * 3
                XCTAssertEqual(b.rows[at], UInt8(10 * s + k))
                XCTAssertEqual(b.rows[at + 1], UInt8(100 + 10 * s + k))
                XCTAssertEqual(b.rows[at + 2], UInt8(200 + k))
            }
        }
        XCTAssertEqual(b.power.count, 4)
        XCTAssertEqual(b.power[0], [3.5, 4.5])
        XCTAssertEqual(b.power[1], [1003.5, 1004.5])
        XCTAssertEqual(b.power[3], [3003.5, 3004.5])
        let first = try f.decodeBlock(0)
        XCTAssertEqual(first.power[0], [0.5, 1.5, 2.5])
    }

    func testWrongMagicIsNotMasks() {
        XCTAssertThrowsError(try MaskFile(data: build(magic: [0x47, 0x4D, 0x42, 0x32]))) {
            XCTAssertEqual($0 as? MaskFileError, .notMasks)
        }
    }

    func testCutInsideBlockTableIsNotMasks() {
        let full = build()
        // 44 header bytes + 24 table bytes: cut in the middle of the table.
        XCTAssertThrowsError(try MaskFile(data: full.prefix(44 + 15))) {
            XCTAssertEqual($0 as? MaskFileError, .notMasks)
        }
        XCTAssertThrowsError(try MaskFile(data: full.prefix(10))) {
            XCTAssertEqual($0 as? MaskFileError, .notMasks)
        }
    }

    func testBlockOfWrongLengthIsDamaged() throws {
        var short = plain(first: 3, count: 2)
        short.removeLast(4)
        let f = try MaskFile(data: build(lastBlockPlain: short))
        XCTAssertThrowsError(try f.decodeBlock(1)) {
            XCTAssertEqual($0 as? MaskFileError, .damaged)
        }
        XCTAssertNoThrow(try f.decodeBlock(0))
    }
}
