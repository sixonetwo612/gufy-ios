import Foundation

// What names a song on the Gufy server: 128 bits worked out of the file's bytes, written as
// 32 lowercase hex characters. It is two standard XXH64 hashes of the same bytes, the first
// with seed 0 and the second with seed 0x5851F42D4C957F2D, each printed as 16 hex characters
// ("%016x"), first then second. The same rule as the desktop player's `content_hash`
// (secret_player src/automix/cache.rs) and the server's analyzer, so the same file gives the
// same name everywhere.
//
// Examples (worked out with the desktop's own code):
//   empty                                   -> "ef46db3751d8e999897274827631d5b3"
//   "abc"                                   -> "44bc2cf5ad7709993c91644f8de65343"
//   "0123456789abcdefghijklmnopqrstu" (31)  -> "80adfc1d42020f39066d89c8a1a6a519"
//   1000 bytes, byte i = (i*7+3) % 256      -> "5f235fa033f1a3fb0d202ba1065dc62c"
//   100000 bytes, byte i = (i*13+5) % 256   -> "35198b2921179eecb6f9233532d2d807"
// Plain XXH64 of "abc" with seed 0 is 0x44bc2cf5ad770999 (the first half above).
enum ContentHash {
    static let secondSeed: UInt64 = 0x5851_F42D_4C95_7F2D

    // The hash of bytes already in memory.
    static func of(_ bytes: Data) -> String {
        var first = XXH64State(seed: 0)
        var second = XXH64State(seed: secondSeed)
        bytes.withUnsafeBytes { raw in
            first.update(raw)
            second.update(raw)
        }
        return String(format: "%016llx%016llx", first.digest(), second.digest())
    }

    // The hash of a whole file, read in pieces (about 1 MB at a time) so a 100 MB song never
    // sits in memory at once. Both hashes are fed from the same pieces in one pass. Throws when
    // the file cannot be read. Gives exactly what `of(Data(contentsOf: url))` would.
    static func ofFile(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var first = XXH64State(seed: 0)
        var second = XXH64State(seed: secondSeed)
        while true {
            guard let piece = try handle.read(upToCount: 1_048_576), !piece.isEmpty else { break }
            piece.withUnsafeBytes { raw in
                first.update(raw)
                second.update(raw)
            }
        }
        return String(format: "%016llx%016llx", first.digest(), second.digest())
    }
}

// Standard XXH64 that can be fed in pieces. Bytes that do not fill a 32-byte stripe wait in
// `pending` until the next piece arrives.
struct XXH64State {
    private static let p1: UInt64 = 0x9E37_79B1_85EB_CA87
    private static let p2: UInt64 = 0xC2B2_AE3D_27D4_EB4F
    private static let p3: UInt64 = 0x1656_67B1_9E37_79F9
    private static let p4: UInt64 = 0x85EB_CA77_C2B2_AE63
    private static let p5: UInt64 = 0x27D4_EB2F_1656_67C5

    private let seed: UInt64
    private var v1: UInt64
    private var v2: UInt64
    private var v3: UInt64
    private var v4: UInt64
    private var total: UInt64 = 0
    private var pending = [UInt8](repeating: 0, count: 32)
    private var pendingCount = 0

    init(seed: UInt64) {
        self.seed = seed
        v1 = seed &+ XXH64State.p1 &+ XXH64State.p2
        v2 = seed &+ XXH64State.p2
        v3 = seed
        v4 = seed &- XXH64State.p1
    }

    private static func rotl(_ x: UInt64, _ r: UInt64) -> UInt64 {
        return (x << r) | (x >> (64 - r))
    }

    private static func round(_ acc: UInt64, _ input: UInt64) -> UInt64 {
        return rotl(acc &+ input &* p2, 31) &* p1
    }

    private static func mergeRound(_ acc: UInt64, _ value: UInt64) -> UInt64 {
        return (acc ^ round(0, value)) &* p1 &+ p4
    }

    private static func load64(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt64 {
        return UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
    }

    private static func load32(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt32 {
        return UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }

    // Takes one full 32-byte stripe starting at `offset`.
    private mutating func stripe(_ raw: UnsafeRawBufferPointer, _ offset: Int) {
        v1 = XXH64State.round(v1, XXH64State.load64(raw, offset))
        v2 = XXH64State.round(v2, XXH64State.load64(raw, offset + 8))
        v3 = XXH64State.round(v3, XXH64State.load64(raw, offset + 16))
        v4 = XXH64State.round(v4, XXH64State.load64(raw, offset + 24))
    }

    mutating func update(_ raw: UnsafeRawBufferPointer) {
        var offset = 0
        let count = raw.count
        total &+= UInt64(count)
        // First top up a half-full stripe left from the last piece.
        if pendingCount > 0 {
            let need = 32 - pendingCount
            let take = min(need, count)
            for i in 0..<take { pending[pendingCount + i] = raw[i] }
            pendingCount += take
            offset = take
            if pendingCount < 32 { return }
            let held = pending
            held.withUnsafeBytes { stripe($0, 0) }
            pendingCount = 0
        }
        // Then whole stripes straight from the piece.
        while count - offset >= 32 {
            stripe(raw, offset)
            offset += 32
        }
        // Keep what is left for next time.
        let rest = count - offset
        if rest > 0 {
            for i in 0..<rest { pending[i] = raw[offset + i] }
            pendingCount = rest
        }
    }

    func digest() -> UInt64 {
        var h: UInt64
        if total >= 32 {
            h = XXH64State.rotl(v1, 1) &+ XXH64State.rotl(v2, 7) &+ XXH64State.rotl(v3, 12) &+ XXH64State.rotl(v4, 18)
            h = XXH64State.mergeRound(h, v1)
            h = XXH64State.mergeRound(h, v2)
            h = XXH64State.mergeRound(h, v3)
            h = XXH64State.mergeRound(h, v4)
        } else {
            h = seed &+ XXH64State.p5
        }
        h = h &+ total
        let tail = pending
        tail.withUnsafeBytes { raw in
            var i = 0
            let n = pendingCount
            while n - i >= 8 {
                h ^= XXH64State.round(0, XXH64State.load64(raw, i))
                h = XXH64State.rotl(h, 27) &* XXH64State.p1 &+ XXH64State.p4
                i += 8
            }
            if n - i >= 4 {
                h ^= UInt64(XXH64State.load32(raw, i)) &* XXH64State.p1
                h = XXH64State.rotl(h, 23) &* XXH64State.p2 &+ XXH64State.p3
                i += 4
            }
            while i < n {
                h ^= UInt64(raw[i]) &* XXH64State.p5
                h = XXH64State.rotl(h, 11) &* XXH64State.p1
                i += 1
            }
        }
        h ^= h >> 33
        h = h &* XXH64State.p2
        h ^= h >> 29
        h = h &* XXH64State.p3
        h ^= h >> 32
        return h
    }
}
