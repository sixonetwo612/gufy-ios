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

    // ---- masks made for another rate ----

    // A 48 kHz song of 18000 frames: 40 slices in blocks of 10. Drums grow with time (4 a slice), bass with pitch
    // (1 every 8 bins), the voice is 7 everywhere, and every bus's power is the slice number.
    private func build48k(firstBlock: Int = 0) -> Data {
        let bins = 1025
        var table: [UInt8] = []
        var packed: [UInt8] = []
        for block in firstBlock..<4 {
            let slices = (block * 10)..<(block * 10 + 10)
            var out: [UInt8] = []
            for s in slices { out += [UInt8](repeating: UInt8(4 * s), count: bins) }
            for _ in slices { out += (0..<bins).map { UInt8($0 / 8) } }
            for _ in slices { out += [UInt8](repeating: 7, count: bins) }
            for _ in 0..<4 { for s in slices { out += le32(Int(Float(s).bitPattern)) } }
            let frame = rawFrame(out)
            table += le32(slices.lowerBound) + le32(10) + le32(frame.count)
            packed += frame
        }
        var d: [UInt8] = [0x47, 0x4D, 0x42, 0x31]
        for v in [1, 48000, 2048, 512, bins] { d += le32(v) }
        d += le64(18000) + le32(40) + le32(10) + le32(4 - firstBlock)
        return Data(d + table + packed)
    }

    func testFittedTo44100ReadsTheSameMomentAndPitch() throws {
        let f = try XCTUnwrap(StemRates.masks(build48k(), rate: 44100))
        XCTAssertEqual(f.rate, 44100)
        XCTAssertEqual(f.size, 2048)
        XCTAssertEqual(f.hop, 512)
        XCTAssertEqual(f.bins, 1025)
        XCTAssertEqual(f.frames, 16538)          // 18000 * 44100 / 48000 = 16537.5
        XCTAssertEqual(f.totalSlices, 37)
        XCTAssertEqual(f.blocks.map { $0.firstSlice }, [0, 10, 20, 30])
        XCTAssertEqual(f.blocks.map { $0.sliceCount }, [10, 10, 10, 7])
        XCTAssertEqual(f.blockIndex(forSlice: 36), 3)

        let b = try f.decodeBlock(2)
        XCTAssertEqual(b.firstSlice, 20)
        XCTAssertEqual(b.rows.count, 10 * 1025 * 3)
        // Slice 20 is centred on frame 9216 = 0.20898 s, which is 48 kHz slice 21.592: drums 86.4.
        // Bin 800 is the pitch of 48 kHz bin 735: bass 91.
        XCTAssertEqual(Array(b.rows[(800 * 3)..<(800 * 3 + 3)]), [86, 91, 7])
        XCTAssertEqual(b.power[0][0], 21.592, accuracy: 0.01)

        // Before the first and after the last source slice: the nearest one. Top bin 1024 is 48 kHz bin 940.8.
        let first = try f.decodeBlock(0), last = try f.decodeBlock(3)
        XCTAssertEqual(Array(first.rows[0..<3]), [0, 0, 7])
        XCTAssertEqual(Array(last.rows.suffix(3)), [156, 117, 7])
    }

    func testFittedTo96000KeepsTheGridAndHoldsTheTop() throws {
        let f = try XCTUnwrap(StemRates.masks(build48k(), rate: 96000))
        XCTAssertEqual(f.bins, 2049)
        XCTAssertEqual(f.totalSlices, 40)
        let b = try f.decodeBlock(1)
        XCTAssertEqual(Array(b.rows[(800 * 3)..<(800 * 3 + 3)]), [40, 100, 7])
        XCTAssertEqual(Array(b.rows[(2000 * 3)..<(2000 * 3 + 3)]), [40, 128, 7])   // above 24 kHz: the top bin
    }

    func testFittedToItsOwnRateChangesNothing() throws {
        let f = try XCTUnwrap(StemRates.masks(build48k(), rate: 48000))
        XCTAssertEqual(f.totalSlices, 40)
        XCTAssertEqual(try f.decodeBlock(3).rows, try MaskFile(data: build48k()).decodeBlock(3).rows)
    }

    func testAPartOfASongIsNotFittedToAnotherRate() {
        XCTAssertNil(StemRates.masks(build48k(firstBlock: 1), rate: 44100))
        XCTAssertNil(StemRates.masks(build48k(), rate: 22050))
        XCTAssertNil(StemRates.masks(build(), rate: 44100))   // not the mixer's transform size
    }
}
