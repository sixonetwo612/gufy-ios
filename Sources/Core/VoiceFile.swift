import Foundation

// A song's voice as the Gufy server keeps it (`vocals.gvox`, made by the server's
// analyzer/gufy_analyzer/vocals.py; the desktop reads it in secret_player src/karaoke_stem.rs).
// The voice the server separated from the song, at the song's own rate and frame for frame with
// it, so taking it away from the song leaves the music (karaoke).
//
// The file, all little-endian:
//   header (36 bytes): magic "GUFYVOX1" (8), version u32, rate u32, channels u32, frames u64,
//                      frames per block u32, block count u32
//   index: one entry per block, (offset u64, length u32) = 12 bytes; offset counts from the file start
//   blocks: each one zstd frame. Block i holds frames [i*blockFrames, min((i+1)*blockFrames, frames)).
// A block's content is 2 * channels * n bytes (n = frames in that block): first the LOW bytes of all
// its 16-bit values, then the HIGH bytes. The values are channel after channel ([channel][frame]),
// and each channel holds SECOND differences, wrapping at 16 bits:
//   d2[0] = p[0], d2[1] = p[1] - p[0], d2[k] = (p[k] - p[k-1]) - (p[k-1] - p[k-2]) for k >= 2
// so decoding is two running sums with 16-bit wrap: d1[0] = d2[0]; d1[k] = d1[k-1] + d2[k] for
// k >= 2 and d1[1] = d2[1]; then p[0] = d1[0], p[k] = p[k-1] + d1[k]. Each block starts afresh.
// A sample's float value is p / 32767.
//
// Example (one channel, one block of 4 frames, p = [100, 103, 101, 101]):
//   d1 = [100, 3, -2, 0], d2 = [100, 3, -5, 2] -> stored low bytes [100, 3, 251, 2], high [0, 0, 255, 0].
enum VoiceFileError: Error, Equatable {
    case notAVoiceFile   // wrong magic, or the header/index does not fit the data
    case damaged         // a block does not unpack to the size it should
}

struct VoiceFile {
    let version: Int
    let rate: Int
    let channels: Int
    let frames: Int
    let blockFrames: Int
    let blockCount: Int

    // Reads the header and index. Throws `.notAVoiceFile` for a wrong magic, channels 0 or above 8,
    // blockFrames 0, rate 0, an index that runs past the data, a block that runs past the data,
    // or blockCount != ceil(frames / blockFrames). Keeps `data` (the blocks stay packed).
    init(data: Data) throws {
        // TODO(builder-A)
        throw VoiceFileError.notAVoiceFile
    }

    // Block `index`'s samples, interleaved (frame 0 channel 0, frame 0 channel 1, frame 1 ...).
    // Count = channels * frames in that block. Throws `.damaged` for a bad block, and
    // `.damaged` for an index out of range.
    func block(_ index: Int) throws -> [Int16] {
        // TODO(builder-A)
        throw VoiceFileError.damaged
    }

    // The whole voice, interleaved, into `out` (room for channels * frames values).
    func decodeAll(into out: UnsafeMutablePointer<Int16>) throws {
        // TODO(builder-A)
        throw VoiceFileError.damaged
    }

    // `count` frames from frame `from` as one channel (the channels' average, as floats, / 32767).
    // Frames before 0 or past the end are 0. Used to line the voice up with the song.
    func mono(from: Int, count: Int) throws -> [Float] {
        // TODO(builder-A)
        return [Float](repeating: 0, count: max(count, 0))
    }
}

// Where the voice sits against the song as the phone decodes it. Usually exactly in place
// (lag 0), but a decoder can be a few frames off; then taking the voice away would fail.
// The same rule as the desktop's `line_up` (secret_player src/karaoke_stem.rs).
enum VoiceLineUp {
    static let window = 16_384          // frames compared
    static let maxLag = 48              // how far either way the voice may sit
    static let singingRMS: Float = 0.004 // a stretch needs this much voice (RMS of the mono voice) to be tried

    // `song`: n mono frames of the song starting at song frame S.
    // `voice`: n + 2 * maxLag mono frames of the voice starting at voice frame S - maxLag.
    // For each slot s in 0...2*maxLag: together = sum over i < n of song[i] * voice[i + s],
    // power = sum over i < n of voice[i + s]^2, removed = 2 * together - power.
    // Takes the slot with the largest `removed` (the first one on a tie). Returns slot - maxLag when
    // power > 0 and removed >= 0.6 * power at that slot, else nil.
    // The answer `lag` means: the voice for song frame f is voice frame f + lag.
    // Examples (maxLag 48):
    //   song == voice[48 ..< 48 + n]                   -> 0
    //   song[i] == voice[i + 48 + 5] for every i       -> 5
    //   song[i] == voice[i + 48 - 7] for every i       -> -7
    //   voice all zeros                                -> nil
    //   song all zeros, voice not                      -> nil (removed = -power < 0.6 * power)
    //   song == 0.5 * voice[48 ..< 48 + n] + music where music is unrelated and quiet -> 0
    // Returns nil when voice.count != song.count + 2 * maxLag or song is empty.
    static func lag(song: [Float], voice: [Float], maxLag: Int = VoiceLineUp.maxLag) -> Int? {
        // TODO(builder-A)
        return nil
    }

    // True when the RMS of `voice` is at least `singingRMS`. Empty -> false.
    static func isSinging(_ voice: [Float]) -> Bool {
        // TODO(builder-A)
        return false
    }
}
