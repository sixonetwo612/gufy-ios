import Foundation

// Unpacks zstd (RFC 8878) data: what the Gufy server's analyzer uses inside each song's voice file
// (vocals.gvox, see VoiceFile). Our own small decoder in plain Swift, as with Inflate: Apple's
// Compression framework has no zstd before iOS 26, and this way it unpacks the same everywhere.
//
// What it must handle: one or more zstd frames back to back (skippable frames are skipped),
// raw / RLE / compressed blocks, Huffman-coded literals (including treeless reuse), FSE-coded
// sequences (predefined, RLE, compressed and repeat modes), repeat offsets, the optional
// content checksum (XXH64 seed 0, low 32 bits; checked when present). No dictionaries: a frame
// that names a dictionary throws `.unsupported`.
//
// Examples:
//   decompress(ZSTD_compress("") at any level) == []
//   decompress(ZSTD_compress("hello hello hello hello")) == the same 23 bytes
//   decompress(bytes, maxOutput: 10) where the content is 11 bytes -> throws .tooBig
//   decompress([0x28, 0xB5, 0x2F]) -> throws .damaged (cut short)
//   decompress(anything not starting with the magic 0xFD2FB528 or a skippable magic) -> .damaged
enum ZstdError: Error, Equatable {
    case damaged       // not zstd, cut short, or a table/stream that does not add up
    case tooBig        // the output would be larger than `maxOutput`
    case badChecksum   // the frame's content checksum does not match
    case unsupported   // a dictionary frame
}

enum Zstd {
    // All frames' content, joined. `maxOutput` caps the total, so damaged input cannot use up memory.
    static func decompress(_ input: [UInt8], maxOutput: Int) throws -> [UInt8] {
        if input.isEmpty { throw ZstdError.damaged }
        return try input.withUnsafeBufferPointer { buffer -> [UInt8] in
            guard let base = buffer.baseAddress else { throw ZstdError.damaged }
            let decoder = ZstdDecoder(input: base, count: buffer.count, maxOutput: maxOutput)
            return try decoder.run()
        }
    }
}

// MARK: - Tables and constants (RFC 8878)

private let zMaxBlock = 131_072

// Literal length codes 0...35: the smallest length of each code and how many extra bits follow it.
private let llBase: [Int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
                             16, 18, 20, 22, 24, 28, 32, 40, 48, 64, 128, 256, 512, 1024, 2048, 4096,
                             8192, 16384, 32768, 65536]
private let llBits: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                             1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12,
                             13, 14, 15, 16]
// Match length codes 0...52.
private let mlBase: [Int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
                             19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34,
                             35, 37, 39, 41, 43, 47, 51, 59, 67, 83, 99, 131, 259, 515, 1027, 2051,
                             4099, 8195, 16387, 32771, 65539]
private let mlBits: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                             0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                             1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11,
                             12, 13, 14, 15, 16]

// The default ("predefined") probability tables. -1 means "less than one".
private let llDefault: [Int] = [4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1,
                                2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1,
                                -1, -1, -1, -1]
private let mlDefault: [Int] = [1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
                                1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
                                1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1,
                                -1, -1, -1, -1, -1]
private let ofDefault: [Int] = [1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
                                1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1]

// Number of leading zero bits helpers: "bit length" of a positive number (1 -> 1, 2 -> 2, 4 -> 3).
@inline(__always) private func bitLength(_ value: Int) -> Int {
    return Int.bitWidth - value.leadingZeroBitCount
}

// MARK: - FSE (finite state entropy) tables

// One decoding table. Each entry packs: symbol (bits 0-7), number of bits to read (8-15), base state (16-31).
private final class FSETable {
    let accuracy: Int
    let entries: UnsafeMutablePointer<UInt32>

    init(accuracy: Int) {
        self.accuracy = accuracy
        entries = UnsafeMutablePointer<UInt32>.allocate(capacity: 1 << accuracy)
        entries.initialize(repeating: 0, count: 1 << accuracy)
    }

    deinit {
        entries.deallocate()
    }
}

// Builds the decoding table from the probabilities (`norm`, one per symbol, -1 = "less than one").
private func buildFSE(_ norm: [Int], _ accuracy: Int) throws -> FSETable {
    let size = 1 << accuracy
    let table = FSETable(accuracy: accuracy)
    var symbols = [UInt8](repeating: 0, count: size)
    var next = [Int](repeating: 0, count: norm.count)
    var high = size - 1
    for s in 0..<norm.count {
        if norm[s] == -1 {
            symbols[high] = UInt8(truncatingIfNeeded: s)
            high -= 1
            next[s] = 1
        } else {
            next[s] = norm[s]
        }
    }
    let step = (size >> 1) + (size >> 3) + 3
    let mask = size - 1
    var pos = 0
    for s in 0..<norm.count {
        var count = norm[s]
        while count > 0 {
            symbols[pos] = UInt8(truncatingIfNeeded: s)
            pos = (pos + step) & mask
            while pos > high { pos = (pos + step) & mask }
            count -= 1
        }
    }
    if pos != 0 { throw ZstdError.damaged }
    for u in 0..<size {
        let s = Int(symbols[u])
        let state = next[s]
        next[s] = state + 1
        let bits = accuracy - (bitLength(state) - 1)
        let base = (state << bits) - size
        table.entries[u] = UInt32(truncatingIfNeeded: s) | (UInt32(truncatingIfNeeded: bits) << 8) | (UInt32(truncatingIfNeeded: base) << 16)
    }
    return table
}

// A table that always gives the same symbol and reads no bits (RLE mode).
private func fseRLE(_ symbol: Int) -> FSETable {
    let table = FSETable(accuracy: 0)
    table.entries[0] = UInt32(truncatingIfNeeded: symbol)
    return table
}

private let defaultLL: FSETable = try! buildFSE(llDefault, 6)
private let defaultML: FSETable = try! buildFSE(mlDefault, 6)
private let defaultOF: FSETable = try! buildFSE(ofDefault, 5)

// Reads bits front to back, least significant bit first. Bits past the end read as zero.
private struct FwdBits {
    let p: UnsafePointer<UInt8>
    let len: Int

    func get(_ pos: Int, _ count: Int) -> Int {
        let b = pos >> 3
        var w: UInt64 = 0
        var i = min(b + 8, len) - 1
        while i >= b {
            w = (w << 8) | UInt64(p[i])
            i -= 1
        }
        let mask: UInt64 = (UInt64(1) << UInt64(count)) - 1
        return Int(truncatingIfNeeded: (w >> UInt64(pos & 7)) & mask)
    }
}

// Reads a table description (the probabilities) from `len` bytes at `p`.
// Returns the accuracy log, the probabilities and the number of bytes the description used.
private func readFSEDescription(_ p: UnsafePointer<UInt8>, _ len: Int, maxAccuracy: Int, maxSymbol: Int) throws -> (Int, [Int], Int) {
    if len <= 0 { throw ZstdError.damaged }
    let reader = FwdBits(p: p, len: len)
    let totalBits = len * 8
    let accuracy = reader.get(0, 4) + 5
    var pos = 4
    if accuracy > maxAccuracy { throw ZstdError.damaged }
    var remaining = (1 << accuracy) + 1
    var threshold = 1 << accuracy
    var nbBits = accuracy + 1
    var symbol = 0
    var previousZero = false
    var norm: [Int] = []
    while remaining > 1 && symbol <= maxSymbol {
        if previousZero {
            var n0 = symbol
            while reader.get(pos, 16) == 0xFFFF {
                n0 += 24
                pos += 16
                if pos > totalBits { throw ZstdError.damaged }
            }
            while reader.get(pos, 2) == 3 {
                n0 += 3
                pos += 2
                if pos > totalBits { throw ZstdError.damaged }
            }
            n0 += reader.get(pos, 2)
            pos += 2
            if n0 > maxSymbol + 1 { throw ZstdError.damaged }
            while symbol < n0 {
                norm.append(0)
                symbol += 1
            }
            previousZero = false
            if pos > totalBits { throw ZstdError.damaged }
            continue
        }
        let most = (2 * threshold - 1) - remaining
        let low = reader.get(pos, nbBits - 1)
        var count: Int
        if low < most {
            count = low
            pos += nbBits - 1
        } else {
            count = reader.get(pos, nbBits)
            if count >= threshold { count -= most }
            pos += nbBits
        }
        count -= 1
        remaining -= abs(count)
        if remaining < 1 { throw ZstdError.damaged }
        norm.append(count)
        symbol += 1
        previousZero = (count == 0)
        while remaining < threshold {
            nbBits -= 1
            threshold >>= 1
        }
        if pos > totalBits { throw ZstdError.damaged }
    }
    if remaining != 1 { throw ZstdError.damaged }
    if symbol > maxSymbol + 1 { throw ZstdError.damaged }
    return (accuracy, norm, (pos + 7) >> 3)
}

// MARK: - Backward bit reader

// Reads a stream backward: the last byte holds a single 1 "end marker" bit, and the bits just below
// it are read first. `pos` counts the bits not read yet; reading more than there are makes it negative
// (the callers treat that as damaged). Bits below the start read as zero.
private struct RevBits {
    let p: UnsafePointer<UInt8>
    let len: Int
    var pos: Int

    init(_ p: UnsafePointer<UInt8>, _ len: Int) throws {
        if len <= 0 { throw ZstdError.damaged }
        let last = p[len - 1]
        if last == 0 { throw ZstdError.damaged }
        self.p = p
        self.len = len
        self.pos = (len - 1) * 8 + (7 - last.leadingZeroBitCount)
    }

    // The `count` bits starting at bit number `bit` (count at most 56).
    @inline(__always) private func get(_ bit: Int, _ count: Int) -> UInt64 {
        let b = bit >> 3
        var w: UInt64 = 0
        if b + 8 <= len {
            w = UInt64(littleEndian: UnsafeRawPointer(p + b).loadUnaligned(as: UInt64.self))
        } else {
            var i = len - 1
            while i >= b {
                w = (w << 8) | UInt64(p[i])
                i -= 1
            }
        }
        let mask: UInt64 = (UInt64(1) << UInt64(count)) - 1
        return (w >> UInt64(bit & 7)) & mask
    }

    // Looks at the next `count` bits without using them.
    @inline(__always) func peek(_ count: Int) -> Int {
        if count == 0 || pos <= 0 { return 0 }
        if pos >= count {
            return Int(truncatingIfNeeded: get(pos - count, count))
        }
        return Int(truncatingIfNeeded: get(0, pos) << UInt64(count - pos))
    }

    @inline(__always) mutating func consume(_ count: Int) {
        pos -= count
    }

    @inline(__always) mutating func read(_ count: Int) -> Int {
        let value = peek(count)
        pos -= count
        return value
    }
}

// MARK: - Huffman table

// Decoding table for the literals: `table[next maxBits bits]` = symbol (low byte) and its code length (high byte).
private final class HufTable {
    let maxBits: Int
    let table: UnsafeMutablePointer<UInt16>

    init(maxBits: Int) {
        self.maxBits = maxBits
        table = UnsafeMutablePointer<UInt16>.allocate(capacity: 1 << maxBits)
        table.initialize(repeating: 0, count: 1 << maxBits)
    }

    deinit {
        table.deallocate()
    }
}

// `weights` are the explicit weights for symbols 0...; the last symbol's weight is worked out from them.
private func buildHuf(_ weights: [Int]) throws -> HufTable {
    var total = 0
    for w in weights where w > 0 {
        total += 1 << (w - 1)
    }
    if total == 0 { throw ZstdError.damaged }
    let maxBits = bitLength(total)
    if maxBits > 12 { throw ZstdError.damaged }
    let left = (1 << maxBits) - total
    if left <= 0 || (left & (left - 1)) != 0 { throw ZstdError.damaged }
    var all = weights
    all.append(bitLength(left))
    let result = HufTable(maxBits: maxBits)
    var pos = 0
    var w = 1
    while w <= maxBits {
        let count = 1 << (w - 1)
        let entryBits = UInt16(maxBits + 1 - w) << 8
        for s in 0..<all.count where all[s] == w {
            let entry = UInt16(truncatingIfNeeded: s) | entryBits
            for k in 0..<count {
                result.table[pos + k] = entry
            }
            pos += count
        }
        w += 1
    }
    return result
}

// Decodes `count` symbols from one backward stream into `dst`.
private func decodeHufStream(_ p: UnsafePointer<UInt8>, _ len: Int, _ huf: HufTable, _ count: Int, _ dst: UnsafeMutablePointer<UInt8>) throws {
    var r = try RevBits(p, len)
    let table = huf.table
    let maxBits = huf.maxBits
    var i = 0
    while i < count {
        let entry = table[r.peek(maxBits)]
        dst[i] = UInt8(truncatingIfNeeded: entry)
        r.consume(Int(entry >> 8))
        i += 1
    }
    // Every bit must be used up exactly.
    if r.pos != 0 { throw ZstdError.damaged }
}

// MARK: - The decoder

private final class ZstdDecoder {
    let src: UnsafePointer<UInt8>
    let n: Int
    let limit: Int

    // Output so far (all frames).
    var out: UnsafeMutablePointer<UInt8>
    var outCap: Int
    var outCount = 0

    // The literals of the block being decoded.
    let lit: UnsafeMutablePointer<UInt8>

    // Per frame: the last Huffman table, the last sequence tables and the three repeat offsets.
    var huf: HufTable? = nil
    var llTable: FSETable? = nil
    var ofTable: FSETable? = nil
    var mlTable: FSETable? = nil
    var rep1 = 1
    var rep2 = 4
    var rep3 = 8

    init(input: UnsafePointer<UInt8>, count: Int, maxOutput: Int) {
        src = input
        n = count
        let cap = max(maxOutput, 0)
        limit = cap
        outCap = max(1, min(cap, max(count * 4, 4096)))
        out = UnsafeMutablePointer<UInt8>.allocate(capacity: outCap)
        lit = UnsafeMutablePointer<UInt8>.allocate(capacity: zMaxBlock + 64)
    }

    deinit {
        out.deallocate()
        lit.deallocate()
    }

    // Makes room for `need` more output bytes (the caller has checked the limit).
    func grow(_ need: Int) {
        var newCap = max(outCap * 2, outCount + need)
        if newCap > limit { newCap = max(limit, outCount + need) }
        let bigger = UnsafeMutablePointer<UInt8>.allocate(capacity: newCap)
        memcpy(bigger, out, outCount)
        out.deallocate()
        out = bigger
        outCap = newCap
    }

    // Throws .tooBig when `need` more bytes would pass the limit, else makes room for them.
    @inline(__always) func reserve(_ need: Int) throws {
        if need > limit - outCount { throw ZstdError.tooBig }
        if need > outCap - outCount { grow(need) }
    }

    func readLE(_ at: Int, _ bytes: Int) -> UInt64 {
        var value: UInt64 = 0
        var i = bytes - 1
        while i >= 0 {
            value = (value << 8) | UInt64(src[at + i])
            i -= 1
        }
        return value
    }

    func run() throws -> [UInt8] {
        var p = 0
        while p < n {
            if p + 4 > n { throw ZstdError.damaged }
            let magic = readLE(p, 4)
            if magic >= 0x184D_2A50 && magic <= 0x184D_2A5F {
                // A skippable frame: 4 magic bytes, 4 size bytes, then that many bytes to ignore.
                if p + 8 > n { throw ZstdError.damaged }
                let size = readLE(p + 4, 4)
                if UInt64(p + 8) + size > UInt64(n) { throw ZstdError.damaged }
                p += 8 + Int(size)
                continue
            }
            if magic != 0xFD2F_B528 { throw ZstdError.damaged }
            p += 4
            try decodeFrame(&p)
        }
        return Array(UnsafeBufferPointer(start: out, count: outCount))
    }

    // One frame, starting just after its magic.
    func decodeFrame(_ pp: inout Int) throws {
        var p = pp
        if p >= n { throw ZstdError.damaged }
        let descriptor = Int(src[p])
        p += 1
        if (descriptor & 8) != 0 { throw ZstdError.damaged }
        let single = (descriptor >> 5) & 1
        let sizeFlag = descriptor >> 6
        let hasChecksum = ((descriptor >> 2) & 1) != 0
        let dictFlag = descriptor & 3
        if single == 0 {
            // The window descriptor: not needed, all output stays in memory.
            if p >= n { throw ZstdError.damaged }
            p += 1
        }
        let dictBytes = [0, 1, 2, 4][dictFlag]
        if p + dictBytes > n { throw ZstdError.damaged }
        let dictID = dictBytes > 0 ? readLE(p, dictBytes) : 0
        p += dictBytes
        if dictID != 0 { throw ZstdError.unsupported }
        var sizeBytes = 0
        switch sizeFlag {
        case 0: sizeBytes = single == 1 ? 1 : 0
        case 1: sizeBytes = 2
        case 2: sizeBytes = 4
        default: sizeBytes = 8
        }
        if p + sizeBytes > n { throw ZstdError.damaged }
        var declared: UInt64? = nil
        if sizeBytes > 0 {
            var value = readLE(p, sizeBytes)
            if sizeBytes == 2 { value += 256 }
            declared = value
        }
        p += sizeBytes
        if let d = declared {
            if d > UInt64(limit - outCount) { throw ZstdError.tooBig }
        }

        huf = nil
        llTable = nil
        ofTable = nil
        mlTable = nil
        rep1 = 1
        rep2 = 4
        rep3 = 8
        let frameStart = outCount

        while true {
            if p + 3 > n { throw ZstdError.damaged }
            let header = Int(readLE(p, 3))
            p += 3
            let last = (header & 1) != 0
            let type = (header >> 1) & 3
            let size = header >> 3
            if size > zMaxBlock { throw ZstdError.damaged }
            switch type {
            case 0:
                if p + size > n { throw ZstdError.damaged }
                try reserve(size)
                memcpy(out + outCount, src + p, size)
                outCount += size
                p += size
            case 1:
                if p >= n { throw ZstdError.damaged }
                try reserve(size)
                memset(out + outCount, Int32(src[p]), size)
                outCount += size
                p += 1
            case 2:
                if p + size > n { throw ZstdError.damaged }
                try decodeBlock(p, p + size, frameStart)
                p += size
            default:
                throw ZstdError.damaged
            }
            if last { break }
        }
        if let d = declared {
            if UInt64(outCount - frameStart) != d { throw ZstdError.damaged }
        }
        if hasChecksum {
            if p + 4 > n { throw ZstdError.damaged }
            let want = readLE(p, 4)
            p += 4
            var hash = XXH64State(seed: 0)
            hash.update(UnsafeRawBufferPointer(start: out + frameStart, count: outCount - frameStart))
            if (hash.digest() & 0xFFFF_FFFF) != want { throw ZstdError.badChecksum }
        }
        pp = p
    }

    // MARK: Literals

    // Reads the literals section starting at `p` into `lit`; moves `p` past it and returns the literal count.
    func decodeLiterals(_ pp: inout Int, _ end: Int) throws -> Int {
        var p = pp
        if p >= end { throw ZstdError.damaged }
        let b0 = Int(src[p])
        let type = b0 & 3
        let format = (b0 >> 2) & 3
        if type <= 1 {
            // Raw (0) or one byte repeated (1).
            var size = 0
            var headerBytes = 1
            if format == 0 || format == 2 {
                size = b0 >> 3
            } else if format == 1 {
                if p + 2 > end { throw ZstdError.damaged }
                size = (b0 >> 4) | (Int(src[p + 1]) << 4)
                headerBytes = 2
            } else {
                if p + 3 > end { throw ZstdError.damaged }
                size = (b0 >> 4) | (Int(src[p + 1]) << 4) | (Int(src[p + 2]) << 12)
                headerBytes = 3
            }
            if size > zMaxBlock { throw ZstdError.damaged }
            p += headerBytes
            if type == 0 {
                if p + size > end { throw ZstdError.damaged }
                memcpy(lit, src + p, size)
                pp = p + size
            } else {
                if p >= end { throw ZstdError.damaged }
                memset(lit, Int32(src[p]), size)
                pp = p + 1
            }
            return size
        }

        // Huffman-coded (2) or reusing the last table (3).
        var headerBytes = 5
        var fieldBits = 18
        if format <= 1 {
            headerBytes = 3
            fieldBits = 10
        } else if format == 2 {
            headerBytes = 4
            fieldBits = 14
        }
        if p + headerBytes > end { throw ZstdError.damaged }
        let packed = Int(readLE(p, headerBytes))
        let fieldMask = (1 << fieldBits) - 1
        let regenerated = (packed >> 4) & fieldMask
        let compressed = (packed >> (4 + fieldBits)) & fieldMask
        let fourStreams = format != 0
        if regenerated > zMaxBlock { throw ZstdError.damaged }
        p += headerBytes
        if p + compressed > end { throw ZstdError.damaged }
        let cend = p + compressed

        if type == 2 {
            if p >= cend { throw ZstdError.damaged }
            let hb = Int(src[p])
            var weights: [Int] = []
            if hb >= 128 {
                // Weights stored directly, two per byte.
                let count = hb - 127
                let bytes = (count + 1) >> 1
                if p + 1 + bytes > cend { throw ZstdError.damaged }
                var i = 0
                while i < bytes {
                    let byte = Int(src[p + 1 + i])
                    weights.append(byte >> 4)
                    weights.append(byte & 15)
                    i += 1
                }
                weights.removeLast(weights.count - count)
                p += 1 + bytes
            } else {
                // Weights packed with FSE: a table description, then two interleaved backward streams.
                if hb == 0 || p + 1 + hb > cend { throw ZstdError.damaged }
                let tend = p + 1 + hb
                let (accuracy, norm, used) = try readFSEDescription(src + p + 1, hb, maxAccuracy: 6, maxSymbol: 12)
                let table = try buildFSE(norm, accuracy)
                var r = try RevBits(src + p + 1 + used, tend - (p + 1 + used))
                var s1 = r.read(accuracy)
                var s2 = r.read(accuracy)
                if r.pos < 0 { throw ZstdError.damaged }
                let entries = table.entries
                while true {
                    if weights.count > 253 { throw ZstdError.damaged }
                    var e = entries[s1]
                    weights.append(Int(e & 255))
                    s1 = Int(e >> 16) + r.read(Int((e >> 8) & 255))
                    if r.pos < 0 {
                        weights.append(Int(entries[s2] & 255))
                        break
                    }
                    e = entries[s2]
                    weights.append(Int(e & 255))
                    s2 = Int(e >> 16) + r.read(Int((e >> 8) & 255))
                    if r.pos < 0 {
                        weights.append(Int(entries[s1] & 255))
                        break
                    }
                }
                p = tend
            }
            if weights.count > 255 || weights.isEmpty { throw ZstdError.damaged }
            for w in weights where w > 12 { throw ZstdError.damaged }
            huf = try buildHuf(weights)
        } else {
            if huf == nil { throw ZstdError.damaged }
        }
        guard let table = huf else { throw ZstdError.damaged }

        if !fourStreams {
            try decodeHufStream(src + p, cend - p, table, regenerated, lit)
        } else {
            if p + 6 > cend { throw ZstdError.damaged }
            let s1 = Int(src[p]) | (Int(src[p + 1]) << 8)
            let s2 = Int(src[p + 2]) | (Int(src[p + 3]) << 8)
            let s3 = Int(src[p + 4]) | (Int(src[p + 5]) << 8)
            var q = p + 6
            let s4 = cend - q - s1 - s2 - s3
            if s4 < 1 { throw ZstdError.damaged }
            let segment = (regenerated + 3) >> 2
            let lastCount = regenerated - 3 * segment
            if lastCount < 0 { throw ZstdError.damaged }
            try decodeHufStream(src + q, s1, table, segment, lit)
            q += s1
            try decodeHufStream(src + q, s2, table, segment, lit + segment)
            q += s2
            try decodeHufStream(src + q, s3, table, segment, lit + 2 * segment)
            q += s3
            try decodeHufStream(src + q, cend - q, table, lastCount, lit + 3 * segment)
        }
        pp = cend
        return regenerated
    }

    // MARK: Sequences

    // Picks the table for one of LL / OF / ML by its mode; moves `p` past any table data.
    func sequenceTable(_ mode: Int, _ pp: inout Int, _ end: Int, _ previous: FSETable?, _ predefined: FSETable,
                       maxAccuracy: Int, maxSymbol: Int) throws -> FSETable {
        var p = pp
        let result: FSETable
        if mode == 0 {
            result = predefined
        } else if mode == 1 {
            if p >= end { throw ZstdError.damaged }
            let symbol = Int(src[p])
            if symbol > maxSymbol { throw ZstdError.damaged }
            result = fseRLE(symbol)
            p += 1
        } else if mode == 2 {
            let (accuracy, norm, used) = try readFSEDescription(src + p, end - p, maxAccuracy: maxAccuracy, maxSymbol: maxSymbol)
            result = try buildFSE(norm, accuracy)
            p += used
        } else {
            guard let old = previous else { throw ZstdError.damaged }
            result = old
        }
        pp = p
        return result
    }

    // One compressed block: literals, then sequences that interleave literals and copies.
    func decodeBlock(_ start: Int, _ end: Int, _ frameStart: Int) throws {
        var p = start
        let litCount = try decodeLiterals(&p, end)
        if p >= end { throw ZstdError.damaged }
        let first = Int(src[p])
        var sequenceCount = 0
        if first == 0 {
            p += 1
        } else if first < 128 {
            sequenceCount = first
            p += 1
        } else if first < 255 {
            if p + 2 > end { throw ZstdError.damaged }
            sequenceCount = ((first - 128) << 8) + Int(src[p + 1])
            p += 2
        } else {
            if p + 3 > end { throw ZstdError.damaged }
            sequenceCount = Int(src[p + 1]) + (Int(src[p + 2]) << 8) + 0x7F00
            p += 3
        }
        if sequenceCount == 0 {
            if p != end { throw ZstdError.damaged }
            try reserve(litCount)
            memcpy(out + outCount, lit, litCount)
            outCount += litCount
            return
        }
        if p >= end { throw ZstdError.damaged }
        let modes = Int(src[p])
        p += 1
        if (modes & 3) != 0 { throw ZstdError.damaged }
        let ll = try sequenceTable(modes >> 6, &p, end, llTable, defaultLL, maxAccuracy: 9, maxSymbol: 35)
        llTable = ll
        let of = try sequenceTable((modes >> 4) & 3, &p, end, ofTable, defaultOF, maxAccuracy: 8, maxSymbol: 31)
        ofTable = of
        let ml = try sequenceTable((modes >> 2) & 3, &p, end, mlTable, defaultML, maxAccuracy: 9, maxSymbol: 52)
        mlTable = ml

        var r = try RevBits(src + p, end - p)
        var sl = r.read(ll.accuracy)
        var so = r.read(of.accuracy)
        var sm = r.read(ml.accuracy)
        if r.pos < 0 { throw ZstdError.damaged }

        let llE = ll.entries
        let ofE = of.entries
        let mlE = ml.entries
        var litPos = 0
        var i = 0
        while i < sequenceCount {
            let ofCode = Int(ofE[so] & 255)
            let mlCode = Int(mlE[sm] & 255)
            let llCode = Int(llE[sl] & 255)
            let offsetValue = (1 << ofCode) + r.read(ofCode)
            let matchLength = mlBase[mlCode] + r.read(mlBits[mlCode])
            let litLength = llBase[llCode] + r.read(llBits[llCode])
            if r.pos < 0 { throw ZstdError.damaged }

            // Work out the real offset (values 1...3 mean "one of the last offsets").
            var offset = 0
            if offsetValue > 3 {
                offset = offsetValue - 3
                rep3 = rep2
                rep2 = rep1
                rep1 = offset
            } else {
                let index = offsetValue - 1 + (litLength == 0 ? 1 : 0)
                if index == 0 {
                    offset = rep1
                } else {
                    if index == 3 {
                        offset = rep1 - 1
                        if offset <= 0 { throw ZstdError.damaged }
                    } else if index == 1 {
                        offset = rep2
                    } else {
                        offset = rep3
                    }
                    if index == 1 {
                        rep2 = rep1
                        rep1 = offset
                    } else {
                        rep3 = rep2
                        rep2 = rep1
                        rep1 = offset
                    }
                }
            }

            if litLength > litCount - litPos { throw ZstdError.damaged }
            try reserve(litLength + matchLength)
            let dst = out + outCount
            memcpy(dst, lit + litPos, litLength)
            litPos += litLength
            outCount += litLength
            if offset > outCount - frameStart { throw ZstdError.damaged }
            let to = out + outCount
            let from = to - offset
            if offset >= matchLength {
                memcpy(to, from, matchLength)
            } else {
                // The copy overlaps what it is writing: go byte by byte.
                var k = 0
                while k < matchLength {
                    to[k] = from[k]
                    k += 1
                }
            }
            outCount += matchLength

            if i < sequenceCount - 1 {
                let le = llE[sl]
                sl = Int(le >> 16) + r.read(Int((le >> 8) & 255))
                let me = mlE[sm]
                sm = Int(me >> 16) + r.read(Int((me >> 8) & 255))
                let oe = ofE[so]
                so = Int(oe >> 16) + r.read(Int((oe >> 8) & 255))
                if r.pos < 0 { throw ZstdError.damaged }
            }
            i += 1
        }
        if r.pos != 0 { throw ZstdError.damaged }
        // Literals left over after the last sequence go to the end.
        let rest = litCount - litPos
        try reserve(rest)
        memcpy(out + outCount, lit + litPos, rest)
        outCount += rest
    }
}
