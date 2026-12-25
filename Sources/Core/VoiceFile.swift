import Accelerate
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

    // The whole file (the blocks stay packed) and where each block sits in it.
    private let data: Data
    private let blockOffsets: [Int]
    private let blockLengths: [Int]

    private static let headerSize = 36
    private static let entrySize = 12
    // No block may unpack to more than this many bytes (guards against a header that lies).
    private static let maxBlockBytes = 1 << 28

    // Reads the header and index. Throws `.notAVoiceFile` for a wrong magic, channels 0 or above 8,
    // blockFrames 0, rate 0, an index that runs past the data, a block that runs past the data,
    // or blockCount != ceil(frames / blockFrames). Keeps `data` (the blocks stay packed).
    init(data: Data) throws {
        // Work on a copy that starts at index 0, so the offsets below are plain numbers.
        let whole = data.startIndex == 0 ? data : Data(data)
        if whole.count < VoiceFile.headerSize { throw VoiceFileError.notAVoiceFile }
        let magic: [UInt8] = [0x47, 0x55, 0x46, 0x59, 0x56, 0x4F, 0x58, 0x31]   // "GUFYVOX1"
        for i in 0..<8 where whole[i] != magic[i] { throw VoiceFileError.notAVoiceFile }

        // Reads a 32-bit little-endian number at a position.
        func word(_ at: Int) -> UInt64 {
            let b0 = UInt64(whole[at])
            let b1 = UInt64(whole[at + 1]) << 8
            let b2 = UInt64(whole[at + 2]) << 16
            let b3 = UInt64(whole[at + 3]) << 24
            return b0 | b1 | b2 | b3
        }
        let versionValue = word(8)
        let rateValue = word(12)
        let channelValue = word(16)
        let framesValue = word(20) | (word(24) << 32)
        let blockFramesValue = word(28)
        let blockCountValue = word(32)

        if rateValue == 0 || channelValue == 0 || channelValue > 8 || blockFramesValue == 0 {
            throw VoiceFileError.notAVoiceFile
        }
        // A voice longer than this cannot be real; it also keeps the sums below from overflowing.
        if framesValue > (UInt64(1) << 48) { throw VoiceFileError.notAVoiceFile }
        let expectedBlocks = (framesValue + blockFramesValue - 1) / blockFramesValue
        if blockCountValue != expectedBlocks { throw VoiceFileError.notAVoiceFile }

        let count = Int(blockCountValue)
        let indexEnd = UInt64(VoiceFile.headerSize) + UInt64(count) * UInt64(VoiceFile.entrySize)
        if indexEnd > UInt64(whole.count) { throw VoiceFileError.notAVoiceFile }

        var offsets = [Int](repeating: 0, count: count)
        var lengths = [Int](repeating: 0, count: count)
        for i in 0..<count {
            let at = VoiceFile.headerSize + i * VoiceFile.entrySize
            let offset = word(at) | (word(at + 4) << 32)
            let length = word(at + 8)
            if offset > UInt64(whole.count) || length > UInt64(whole.count) - offset {
                throw VoiceFileError.notAVoiceFile
            }
            offsets[i] = Int(offset)
            lengths[i] = Int(length)
        }

        self.version = Int(versionValue)
        self.rate = Int(rateValue)
        self.channels = Int(channelValue)
        self.frames = Int(framesValue)
        self.blockFrames = Int(blockFramesValue)
        self.blockCount = count
        self.data = whole
        self.blockOffsets = offsets
        self.blockLengths = lengths
    }

    // How many frames block `index` holds (the last one may be short).
    private func framesIn(_ index: Int) -> Int {
        let start = index * blockFrames
        return min(blockFrames, frames - start)
    }

    // Unpacks block `index` into `out` (room for channels * framesIn(index) values), interleaved.
    private func decodeBlock(_ index: Int, into out: UnsafeMutablePointer<Int16>) throws {
        if index < 0 || index >= blockCount { throw VoiceFileError.damaged }
        let n = framesIn(index)
        let channelCount = channels
        let expected = 2 * channelCount * n
        if expected > VoiceFile.maxBlockBytes { throw VoiceFileError.damaged }
        let offset = blockOffsets[index]
        let length = blockLengths[index]
        let packed = [UInt8](data[offset..<(offset + length)])
        let planes: [UInt8]
        do {
            planes = try Zstd.decompress(packed, maxOutput: expected)
        } catch {
            throw VoiceFileError.damaged
        }
        if planes.count != expected { throw VoiceFileError.damaged }
        planes.withUnsafeBufferPointer { raw in
            guard let base = raw.baseAddress else { return }
            let low = base                          // all the low bytes come first
            let high = base + channelCount * n      // then all the high bytes
            for c in 0..<channelCount {
                // Two running sums with 16-bit wrap undo the second differences.
                var step: Int16 = 0
                var sample: Int16 = 0
                let lowRow = low + c * n
                let highRow = high + c * n
                var k = 0
                while k < n {
                    let second = Int16(bitPattern: UInt16(lowRow[k]) | (UInt16(highRow[k]) << 8))
                    step = k < 2 ? second : second &+ step
                    sample = k == 0 ? step : step &+ sample
                    out[k * channelCount + c] = sample
                    k += 1
                }
            }
        }
    }

    // Block `index`'s samples, interleaved (frame 0 channel 0, frame 0 channel 1, frame 1 ...).
    // Count = channels * frames in that block. Throws `.damaged` for a bad block, and
    // `.damaged` for an index out of range.
    func block(_ index: Int) throws -> [Int16] {
        if index < 0 || index >= blockCount { throw VoiceFileError.damaged }
        let total = channels * framesIn(index)
        if total * 2 > VoiceFile.maxBlockBytes { throw VoiceFileError.damaged }
        var failure: Error? = nil
        let result = [Int16](unsafeUninitializedCapacity: total) { buffer, initialized in
            initialized = 0
            guard let base = buffer.baseAddress else { return }
            do {
                try self.decodeBlock(index, into: base)
                initialized = total
            } catch {
                failure = error
            }
        }
        if let failure = failure { throw failure }
        return result
    }

    // The whole voice, interleaved, into `out` (room for channels * frames values).
    // The blocks are independent, so they are unpacked side by side on all cores.
    func decodeAll(into out: UnsafeMutablePointer<Int16>) throws {
        if blockCount == 0 { return }
        let lock = NSLock()
        var failure: Error? = nil
        let perBlock = blockFrames * channels
        DispatchQueue.concurrentPerform(iterations: blockCount) { index in
            lock.lock()
            let stop = failure != nil
            lock.unlock()
            if stop { return }
            do {
                try self.decodeBlock(index, into: out + index * perBlock)
            } catch {
                lock.lock()
                if failure == nil { failure = error }
                lock.unlock()
            }
        }
        if let failure = failure { throw failure }
    }

    // `count` frames from frame `from` as one channel (the channels' average, as floats, / 32767).
    // Frames before 0 or past the end are 0. Used to line the voice up with the song.
    func mono(from: Int, count: Int) throws -> [Float] {
        if count <= 0 { return [] }
        var result = [Float](repeating: 0, count: count)
        // The part of the request that lies inside the voice: frames lo ..< hi.
        let lo = max(from, 0)
        let hi = from > Int.max - count ? frames : min(from + count, frames)
        if lo >= hi { return result }

        let channelCount = channels
        let scale = Float(channelCount) * 32767
        var index = lo / blockFrames
        while index * blockFrames < hi {
            let samples = try block(index)
            let blockStart = index * blockFrames
            let blockEnd = blockStart + samples.count / channelCount
            var frame = max(lo, blockStart)
            let last = min(hi, blockEnd)
            while frame < last {
                let at = (frame - blockStart) * channelCount
                var sum = 0
                for c in 0..<channelCount { sum += Int(samples[at + c]) }
                result[frame - from] = Float(sum) / scale
                frame += 1
            }
            index += 1
        }
        return result
    }
}

// Where the voice sits against the song as the phone decodes it. Usually exactly in place
// (lag 0), but a decoder can be a few frames off; then taking the voice away would fail.
// The same rule as the desktop's `line_up` (secret_player src/karaoke_stem.rs).
enum VoiceLineUp {
    static let window = 16_384          // frames compared
    // How far either way the voice may sit. An MP3 without a Xing/LAME header is decoded 529 frames later by the
    // server (ffmpeg) than by the phone, other MP3 cases reach 1105, and AAC's lead-in is 2112.
    static let maxLag = 2400
    static let singingRMS: Float = 0.004 // a stretch needs this much voice (RMS of the mono voice) to be tried

    // One stretch of the song against the voice, for every place (slot) the voice could sit.
    struct Match: Sendable {
        let removed: [Double]   // per slot: how much sound goes away when the voice is taken off the song there
        let power: [Double]     // per slot: how much voice there is
    }

    // `song`: n mono frames of the song starting at song frame S.
    // `voice`: n + 2 * maxLag mono frames of the voice starting at voice frame S - maxLag.
    // For each slot s in 0...2*maxLag: together = sum over i < n of song[i] * voice[i + s],
    // power = sum over i < n of voice[i + s]^2, removed = 2 * together - power.
    // Nil when voice.count != song.count + 2 * maxLag or song is empty.
    static func match(song: [Float], voice: [Float], maxLag: Int = VoiceLineUp.maxLag) -> Match? {
        let n = song.count
        if n == 0 || maxLag < 0 || voice.count != n + 2 * maxLag { return nil }
        // In doubles, as a float sum over a whole stretch would lose the small differences between slots.
        let s = vDSP.floatToDouble(song)
        let v = vDSP.floatToDouble(voice)
        var removed = [Double](repeating: 0, count: 2 * maxLag + 1)
        var power = removed
        s.withUnsafeBufferPointer { sp in
            v.withUnsafeBufferPointer { vp in
                guard let a = sp.baseAddress, let b = vp.baseAddress else { return }
                for slot in 0...(2 * maxLag) {
                    var together = 0.0
                    var own = 0.0
                    vDSP_dotprD(a, 1, b + slot, 1, &together, vDSP_Length(n))
                    vDSP_svesqD(b + slot, 1, &own, vDSP_Length(n))
                    removed[slot] = 2 * together - own
                    power[slot] = own
                }
            }
        }
        return Match(removed: removed, power: power)
    }

    // The place that fits all the stretches together best: the slot with the largest summed `removed` (the first
    // one on a tie). Returns slot - maxLag when its power > 0 and removed >= 0.6 * power, else nil.
    // Several stretches matter because a held note looks almost the same one wave later; another note does not.
    // The answer `lag` means: the voice for song frame f is voice frame f + lag.
    static func lag(of matches: [Match]) -> Int? {
        guard let slots = matches.first?.removed.count, slots % 2 == 1,
              matches.allSatisfy({ $0.removed.count == slots && $0.power.count == slots }) else { return nil }
        var best = 0
        var bestRemoved = -Double.infinity
        for slot in 0..<slots {
            let removed = matches.reduce(0) { $0 + $1.removed[slot] }
            if removed > bestRemoved { best = slot; bestRemoved = removed }
        }
        let power = matches.reduce(0) { $0 + $1.power[best] }
        return power > 0 && bestRemoved >= 0.6 * power ? best - slots / 2 : nil
    }

    // The same for one stretch. Examples (maxLag 48):
    //   song == voice[48 ..< 48 + n]                   -> 0
    //   song[i] == voice[i + 48 + 5] for every i       -> 5
    //   song[i] == voice[i + 48 - 7] for every i       -> -7
    //   voice all zeros                                -> nil
    //   song all zeros, voice not                      -> nil (removed = -power < 0.6 * power)
    //   song == 0.5 * voice[48 ..< 48 + n] + music where music is unrelated and quiet -> nil
    static func lag(song: [Float], voice: [Float], maxLag: Int = VoiceLineUp.maxLag) -> Int? {
        match(song: song, voice: voice, maxLag: maxLag).flatMap { lag(of: [$0]) }
    }

    // True when the RMS of `voice` is at least `singingRMS`. Empty -> false.
    static func isSinging(_ voice: [Float]) -> Bool {
        if voice.isEmpty { return false }
        var sum = 0.0
        for value in voice { sum += Double(value) * Double(value) }
        let rms = (sum / Double(voice.count)).squareRoot()
        return rms >= Double(singingRMS)
    }
}
