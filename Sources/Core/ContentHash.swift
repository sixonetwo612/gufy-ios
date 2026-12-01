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
        // TODO(core): two XXH64 runs (seed 0 and secondSeed) over the same bytes.
        return ""
    }

    // The hash of a whole file, read in pieces (about 1 MB at a time) so a 100 MB song never
    // sits in memory at once. Both hashes are fed from the same pieces in one pass. Throws when
    // the file cannot be read. Gives exactly what `of(Data(contentsOf: url))` would.
    static func ofFile(at url: URL) throws -> String {
        // TODO(core): streaming XXH64 state (32-byte stripes, 4 lanes) for both seeds.
        return ""
    }
}
