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
        // TODO(builder-A)
        throw ZstdError.damaged
    }
}
