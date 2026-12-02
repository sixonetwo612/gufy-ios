import Foundation

// A small raw DEFLATE decoder (RFC 1951) written in plain Swift, plus a CRC32 for gzip.
// Apple's Compression framework gave wrong answers for valid data on the iOS 18 simulator,
// so we decode it ourselves. It is modelled on zlib's "puff.c": simple and slow, but correct.
// Any malformed input throws an InflateError; it never traps.

enum InflateError: Error, Equatable {
    case truncated      // ran past the end of the input
    case badCode        // a Huffman code that does not exist
    case badDistance    // a copy that reaches before the start of the output
    case badStored      // stored block whose LEN and NLEN do not match
    case badBlock       // unknown block type or broken block header
    case tooBig         // more output than the caller expected
}

// A canonical Huffman table: how many codes of each length, and the symbols in code order.
private struct HuffmanTable {
    var count: [Int]
    var symbol: [Int]

    init(lengths: [Int]) throws {
        var counts = [Int](repeating: 0, count: 16)
        for len in lengths {
            guard len >= 0 && len <= 15 else { throw InflateError.badBlock }
            counts[len] += 1
        }
        // Reject codes that use more bit patterns than exist (over-subscribed).
        var left = 1
        for len in 1...15 {
            left <<= 1
            left -= counts[len]
            if left < 0 { throw InflateError.badBlock }
        }
        var offsets = [Int](repeating: 0, count: 16)
        for len in 1..<15 {
            offsets[len + 1] = offsets[len] + counts[len]
        }
        var symbols = [Int](repeating: 0, count: lengths.count)
        for (sym, len) in lengths.enumerated() where len != 0 {
            symbols[offsets[len]] = sym
            offsets[len] += 1
        }
        count = counts
        symbol = symbols
    }
}

// Reads bits from the input, least significant bit first.
private struct BitReader {
    let data: [UInt8]
    var pos = 0
    var bitBuf: UInt32 = 0
    var bitCnt = 0

    init(_ data: [UInt8]) {
        self.data = data
    }

    // Reads n bits (0...13) as a number.
    mutating func bits(_ n: Int) throws -> Int {
        var value = bitBuf
        while bitCnt < n {
            guard pos < data.count else { throw InflateError.truncated }
            value |= UInt32(data[pos]) << UInt32(bitCnt)
            pos += 1
            bitCnt += 8
        }
        bitBuf = value >> UInt32(n)
        bitCnt -= n
        let mask = (UInt32(1) << UInt32(n)) - 1
        return Int(value & mask)
    }

    // Reads one symbol using a Huffman table, one bit at a time.
    mutating func decode(_ table: HuffmanTable) throws -> Int {
        var code = 0
        var first = 0
        var index = 0
        for len in 1...15 {
            code |= try bits(1)
            let c = table.count[len]
            if code - c < first {
                let at = index + (code - first)
                guard at >= 0 && at < table.symbol.count else { throw InflateError.badCode }
                return table.symbol[at]
            }
            index += c
            first += c
            first <<= 1
            code <<= 1
        }
        throw InflateError.badCode
    }
}

enum Inflate {
    private static let lengthBase: [Int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                            35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                             3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase: [Int] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                                          257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                                          8193, 12289, 16385, 24577]
    private static let distExtra: [Int] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                                           7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    // The order the code-length code lengths are stored in a dynamic block.
    private static let codeLengthOrder: [Int] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    // Decodes raw DEFLATE data. Throws if the output would be longer than expectedSize + 1
    // (the caller compares the exact size itself).
    static func raw(_ input: [UInt8], expectedSize: Int) throws -> [UInt8] {
        guard expectedSize >= 0 else { throw InflateError.tooBig }
        let limit = expectedSize + 1
        var reader = BitReader(input)
        var out: [UInt8] = []
        out.reserveCapacity(min(limit, 1 << 20))

        // The fixed Huffman tables (block type 1).
        var fixedLengths = [Int](repeating: 8, count: 144)
        fixedLengths += [Int](repeating: 9, count: 112)
        fixedLengths += [Int](repeating: 7, count: 24)
        fixedLengths += [Int](repeating: 8, count: 8)
        let fixedLit = try HuffmanTable(lengths: fixedLengths)
        let fixedDist = try HuffmanTable(lengths: [Int](repeating: 5, count: 30))

        while true {
            let last = try reader.bits(1)
            let type = try reader.bits(2)
            if type == 0 {
                // Stored block: skip to a byte boundary, then LEN, NLEN and raw bytes.
                reader.bitBuf = 0
                reader.bitCnt = 0
                guard reader.pos + 4 <= input.count else { throw InflateError.truncated }
                let len = Int(input[reader.pos]) | (Int(input[reader.pos + 1]) << 8)
                let nlen = Int(input[reader.pos + 2]) | (Int(input[reader.pos + 3]) << 8)
                reader.pos += 4
                guard len == (~nlen & 0xFFFF) else { throw InflateError.badStored }
                guard reader.pos + len <= input.count else { throw InflateError.truncated }
                guard out.count + len <= limit else { throw InflateError.tooBig }
                out.append(contentsOf: input[reader.pos..<(reader.pos + len)])
                reader.pos += len
            } else if type == 1 || type == 2 {
                let litTable: HuffmanTable
                let distTable: HuffmanTable
                if type == 1 {
                    litTable = fixedLit
                    distTable = fixedDist
                } else {
                    let nlen = try reader.bits(5) + 257
                    let ndist = try reader.bits(5) + 1
                    let ncode = try reader.bits(4) + 4
                    guard nlen <= 286 && ndist <= 30 else { throw InflateError.badBlock }
                    var codeLengths = [Int](repeating: 0, count: 19)
                    for i in 0..<ncode {
                        codeLengths[codeLengthOrder[i]] = try reader.bits(3)
                    }
                    let codeTable = try HuffmanTable(lengths: codeLengths)
                    var lengths: [Int] = []
                    while lengths.count < nlen + ndist {
                        let sym = try reader.decode(codeTable)
                        if sym < 16 {
                            lengths.append(sym)
                        } else {
                            var prev = 0
                            var repeatCount = 0
                            if sym == 16 {
                                guard let lastLen = lengths.last else { throw InflateError.badBlock }
                                prev = lastLen
                                let extra = try reader.bits(2)
                                repeatCount = 3 + extra
                            } else if sym == 17 {
                                let extra = try reader.bits(3)
                                repeatCount = 3 + extra
                            } else {
                                let extra = try reader.bits(7)
                                repeatCount = 11 + extra
                            }
                            guard lengths.count + repeatCount <= nlen + ndist else { throw InflateError.badBlock }
                            lengths += [Int](repeating: prev, count: repeatCount)
                        }
                    }
                    // Code 256 (end of block) must have a code.
                    guard lengths[256] != 0 else { throw InflateError.badBlock }
                    litTable = try HuffmanTable(lengths: Array(lengths[0..<nlen]))
                    distTable = try HuffmanTable(lengths: Array(lengths[nlen..<(nlen + ndist)]))
                }
                // Decode the block's symbols until the end-of-block code.
                while true {
                    var sym = try reader.decode(litTable)
                    if sym < 256 {
                        guard out.count < limit else { throw InflateError.tooBig }
                        out.append(UInt8(sym))
                    } else if sym == 256 {
                        break
                    } else {
                        sym -= 257
                        guard sym < 29 else { throw InflateError.badCode }
                        let lenExtra = try reader.bits(lengthExtra[sym])
                        let copyLen = lengthBase[sym] + lenExtra
                        let dsym = try reader.decode(distTable)
                        guard dsym < 30 else { throw InflateError.badCode }
                        let distExtraBits = try reader.bits(distExtra[dsym])
                        let dist = distBase[dsym] + distExtraBits
                        guard dist <= out.count else { throw InflateError.badDistance }
                        guard out.count + copyLen <= limit else { throw InflateError.tooBig }
                        // Copy one byte at a time so overlapping copies (dist < length) work.
                        for _ in 0..<copyLen {
                            out.append(out[out.count - dist])
                        }
                    }
                }
            } else {
                throw InflateError.badBlock
            }
            if last == 1 { break }
        }
        return out
    }
}

// CRC32 as gzip uses it (IEEE polynomial, table based).
enum CRC32 {
    private static let table: [UInt32] = {
        var result = [UInt32](repeating: 0, count: 256)
        for n in 0..<256 {
            var c = UInt32(n)
            for _ in 0..<8 {
                if c & 1 != 0 {
                    c = 0xEDB8_8320 ^ (c >> 1)
                } else {
                    c = c >> 1
                }
            }
            result[n] = c
        }
        return result
    }()

    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFF_FFFF
    }
}
