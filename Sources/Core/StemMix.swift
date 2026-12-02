import Foundation

// Phase 7B: the 4-part stem mixer (voice, drums, bass, other).
//
// The Gufy server keeps, per song and rate, "masks": for every short slice of the song and every
// frequency bin, how much of the sound there belongs to the drums, the bass and the voice ("other" is
// whatever is left). The phone turns each part up or down by running the song through a short
// Fourier transform, scaling each bin by a weighted mix of its masks, and turning it back into sound.
// This is the same maths as the desktop player's `Stems::buses` (secret_player src/automix/stems.rs),
// but with one weighted gain per bin instead of four separate buses.
//
// CONTRACT (Phase 7B): the shared types both halves of the feature use. Bodies marked TODO(core) are
// filled in by the core worker; the app worker builds on these signatures only.

// MARK: - The server's answer

// `GET /api/analysis/{hash}/masks/{rate}?from=<slice>&to=<slice>` (gufy_server src/analysis.rs `masks`,
// made by analyzer/gufy_analyzer/masks.py). All little-endian:
//   "GMB1"                                              4 bytes
//   version, rate, size, hop, bins          u32 each    20 bytes
//   frames                                  u64          8 bytes
//   total slices, block slices              u32 each     8 bytes
//   block count                             u32          4 bytes
//   per block: first slice, slice count, byte length (u32 each, 12 bytes)
//   the blocks, back to back, each one zstd frame
// A block unpacks to: three planes of masks, drums then bass then voice, each `count * bins` bytes
// (slice after slice, one byte a bin, in 255ths of the power), then the four buses' power per slice
// (drums, bass, voice, other), each `count` float32s.
// Slice `s` covers the song's frames `s * hop - size ..< s * hop` (Hann window, size = 4 * hop).
// At 44.1/48 kHz size is 2048, hop 512, bins 1025; at 88.2/96 kHz size 4096, hop 1024, bins 2049.
enum MaskFileError: Error, Equatable {
    case notMasks   // wrong magic, or the header/table does not fit the data
    case damaged    // a block does not unpack to the size it should
}

// One unpacked block, ready for the audio thread.
struct MaskBlock: Sendable {
    let firstSlice: Int
    let sliceCount: Int
    let bins: Int
    // `sliceCount * bins * 3` bytes laid out [slice][bin][drums, bass, voice] (the desktop's layout),
    // so one slice is one run of `bins * 3` bytes.
    let rows: [UInt8]
    // Each bus's power per slice: [drums, bass, voice, other], each `sliceCount` long.
    let power: [[Float]]
}

struct MaskFile: Sendable {
    let version: Int
    let rate: Int
    let size: Int
    let hop: Int
    let bins: Int
    let frames: Int
    let totalSlices: Int
    let blockSlices: Int
    // The blocks in this answer, in order: their first slice and slice count. (The core worker may add
    // private stored properties, e.g. the data and each block's byte range.)
    let blocks: [(firstSlice: Int, sliceCount: Int)]

    // Reads the header and block table. The blocks stay packed until `decodeBlock`.
    // Throws `.notMasks` for a wrong magic or a table that does not fit `data`.
    init(data: Data) throws {
        // TODO(core): parse.
        throw MaskFileError.notMasks
    }

    // Which block in `blocks` holds `slice`, or nil.
    func blockIndex(forSlice slice: Int) -> Int? {
        // TODO(core)
        nil
    }

    // Unpacks block `index` (zstd, then planes -> interleaved rows). Throws `.damaged` if it does not
    // unpack to exactly `3 * count * bins + 4 * 4 * count` bytes.
    func decodeBlock(_ index: Int) throws -> MaskBlock {
        // TODO(core)
        throw MaskFileError.damaged
    }

    // The slice whose window ends at song frame `frame`: frame / hop (for frame a multiple of hop).
    static func slice(endingAt frame: Int, hop: Int) -> Int {
        hop > 0 ? frame / hop : 0
    }
}

// MARK: - How loud each part is

struct StemLevels: Codable, Equatable, Sendable {
    // Each 0...1. All 1 = the song as it is.
    var voice: Float = 1
    var drums: Float = 1
    var bass: Float = 1
    var other: Float = 1

    static let flat = StemLevels()
    static let noVoice = StemLevels(voice: 0, drums: 1, bass: 1, other: 1)
    static let onlyVoice = StemLevels(voice: 1, drums: 0, bass: 0, other: 0)
    static let noDrums = StemLevels(voice: 1, drums: 0, bass: 1, other: 1)

    var isFlat: Bool { voice >= 0.999 && drums >= 0.999 && bass >= 0.999 && other >= 0.999 }

    // The gain at one bin from its three mask bytes:
    //   (drums * d + bass * b + voice * v + other * max(0, 255 - d - b - v)) / 255
    // Examples: flat levels give 1 for any bytes whose sum is <= 255; noVoice with (0, 0, 255) gives 0;
    // noVoice with (51, 51, 102) gives (51 + 51 + 51) / 255 = 0.6.
    func gain(drums d: UInt8, bass b: UInt8, voice v: UInt8) -> Float {
        // TODO(core)
        1
    }
}

// MARK: - What the audio thread reads

// A view of the unpacked masks around the playing position: up to two blocks (the one playing and the
// next). The memory belongs to the app side, which keeps it alive until the audio thread has moved on.
// A slice with no row here plays unchanged (gain 1).
struct StemMaskSpan {
    var rows: UnsafePointer<UInt8>?   // `sliceCount * bins * 3` bytes, as in MaskBlock.rows
    var firstSlice: Int = 0
    var sliceCount: Int = 0
}

struct StemMaskWindow {
    var bins: Int = 0
    var current = StemMaskSpan()
    var next = StemMaskSpan()

    // The `bins * 3` bytes for `slice`, or nil when neither span holds it (or `bins` does not match).
    func row(slice: Int, bins wanted: Int) -> UnsafePointer<UInt8>? {
        // TODO(core)
        nil
    }
}

// MARK: - The real-time part

// A streaming short-time Fourier transform, stereo, in place. Like the desktop: Hann window going in and
// coming out, 3/4 overlap (hop = size / 4), one complex transform per slice with the left channel as the
// real part and the right as the imaginary part (a real gain scales a bin and its mirror alike, so the
// channels come back apart), output scaled by 1 / (size * 1.5).
// The sound comes out exactly `latency` (= size) frames late. Everything is allocated in `init`; `process`
// never allocates, locks, logs or touches a class, so it is safe on the audio thread. Call `deallocate`
// once when done.
struct StemProcessor {
    let size: Int
    let hop: Int
    let bins: Int
    var latency: Int { size }

    init(size: Int, hop: Int) {
        self.size = size
        self.hop = hop
        self.bins = size / 2 + 1
        // TODO(core): allocate the transform setup and buffers.
    }

    func deallocate() {
        // TODO(core)
    }

    // Forget the history (after a seek or a new song). The next `latency` frames come out as the plain
    // input, delayed, so a reset never makes a gap of silence.
    func reset() {
        // TODO(core)
    }

    // Runs `frames` frames of `left`/`right` through the mixer, in place. `songFrame` is the song frame of
    // buffer frame 0; if it is not where the last call ended, this resets first. Windows end on song
    // frames that are multiples of `hop`, so the window ending at frame `s * hop` uses mask slice `s`.
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int,
                 songFrame: Int, levels: StemLevels, window: StemMaskWindow) {
        // TODO(core): for now the sound passes through untouched (no delay).
    }
}
