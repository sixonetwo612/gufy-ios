import Accelerate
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
    // The whole answer, and where each block's packed bytes start and how long they are.
    private let data: Data
    private let blockStarts: [Int]
    private let blockLengths: [Int]
    // Set when these masks were made for another rate and are worked out again block by block (see `fitted`).
    private let converted: MaskRateChange?

    // Reads the header and block table. The blocks stay packed until `decodeBlock`.
    // Throws `.notMasks` for a wrong magic or a table that does not fit `data`.
    init(data: Data) throws {
        let headerSize = 44
        let bytes = [UInt8](data)
        guard bytes.count >= headerSize, bytes[0] == 0x47, bytes[1] == 0x4D, bytes[2] == 0x42, bytes[3] == 0x31 else {
            throw MaskFileError.notMasks
        }
        // Little-endian number of `width` bytes at `at`.
        func number(_ at: Int, _ width: Int) -> Int {
            var value: UInt64 = 0
            for i in 0..<width { value |= UInt64(bytes[at + i]) << UInt64(8 * i) }
            return Int(truncatingIfNeeded: value)
        }
        version = number(4, 4)
        rate = number(8, 4)
        size = number(12, 4)
        hop = number(16, 4)
        bins = number(20, 4)
        frames = number(24, 8)
        totalSlices = number(32, 4)
        blockSlices = number(36, 4)
        let count = number(40, 4)
        guard count >= 0, count <= (bytes.count - headerSize) / 12 else { throw MaskFileError.notMasks }
        var list: [(firstSlice: Int, sliceCount: Int)] = []
        var starts: [Int] = []
        var lengths: [Int] = []
        var cursor = headerSize + count * 12
        for i in 0..<count {
            let entry = headerSize + i * 12
            list.append((firstSlice: number(entry, 4), sliceCount: number(entry + 4, 4)))
            let length = number(entry + 8, 4)
            starts.append(cursor)
            lengths.append(length)
            cursor += length
        }
        blocks = list
        blockStarts = starts
        blockLengths = lengths
        self.data = Data(bytes)
        converted = nil
    }

    // Masks for `rate` worked out from `source` (made for another rate). Its blocks are cut as the source's are.
    private init(converting source: MaskFile, rate: Int, size: Int, hop: Int, frames: Int, totalSlices: Int) {
        version = source.version
        self.rate = rate
        self.size = size
        self.hop = hop
        bins = size / 2 + 1
        self.frames = frames
        self.totalSlices = totalSlices
        blockSlices = source.blockSlices
        blocks = stride(from: 0, to: totalSlices, by: source.blockSlices).map {
            (firstSlice: $0, sliceCount: min(source.blockSlices, totalSlices - $0))
        }
        blockStarts = []
        blockLengths = []
        data = Data()
        converted = MaskRateChange(source: source, rate: rate, size: size, hop: hop)
    }

    // These masks for a song at `rate`: themselves when they were made for it, else worked out from the other
    // rate's. The server has most songs at 48 kHz only, and a mask says "how much of this pitch at this moment
    // is voice", which is the same question at any rate: only the grid of moments and pitches differs.
    // `size` and `hop` are the transform the mixer uses at `rate`. Nil when the layout does not match, or when
    // only a part of the song is here (its blocks must run from slice 0 to the end without a gap).
    func fitted(to rate: Int, size: Int, hop: Int) -> MaskFile? {
        guard rate > 0, size > 0, hop > 0, self.rate > 0, self.size > 0, self.hop > 0,
              bins == self.size / 2 + 1 else { return nil }
        if rate == self.rate { return size == self.size && hop == self.hop ? self : nil }
        guard converted == nil, frames > 0, blockSlices > 0, totalSlices > 0 else { return nil }
        var next = 0
        for block in blocks {
            guard block.firstSlice == next, block.sliceCount > 0 else { return nil }
            next += block.sliceCount
        }
        guard next == totalSlices else { return nil }
        let newFrames = Int((Double(frames) * Double(rate) / Double(self.rate)).rounded())
        // The last window that still touches the song ends at most `size` frames after it.
        let slices = (newFrames + size - 1) / hop + 1
        return MaskFile(converting: self, rate: rate, size: size, hop: hop, frames: newFrames, totalSlices: slices)
    }

    // Which block in `blocks` holds `slice`, or nil.
    func blockIndex(forSlice slice: Int) -> Int? {
        for (i, block) in blocks.enumerated() where slice >= block.firstSlice && slice < block.firstSlice + block.sliceCount {
            return i
        }
        return nil
    }

    // Unpacks block `index` (zstd, then planes -> interleaved rows). Throws `.damaged` if it does not
    // unpack to exactly `3 * count * bins + 4 * 4 * count` bytes.
    func decodeBlock(_ index: Int) throws -> MaskBlock {
        guard index >= 0, index < blocks.count else { throw MaskFileError.damaged }
        let first = blocks[index].firstSlice
        let count = blocks[index].sliceCount
        if let converted { return try converted.block(firstSlice: first, sliceCount: count, bins: bins) }
        let start = blockStarts[index]
        let length = blockLengths[index]
        guard count >= 0, bins > 0, length >= 0, start + length <= data.count else { throw MaskFileError.damaged }
        let planeBytes = count * bins
        let expected = 3 * planeBytes + 16 * count
        let packed = [UInt8](data[data.startIndex + start ..< data.startIndex + start + length])
        let plain: [UInt8]
        do {
            plain = try Zstd.decompress(packed, maxOutput: expected)
        } catch {
            throw MaskFileError.damaged
        }
        guard plain.count == expected else { throw MaskFileError.damaged }
        // Planes (drums, bass, voice) -> one run of [drums, bass, voice] per bin.
        var rows = [UInt8](repeating: 0, count: 3 * planeBytes)
        for plane in 0..<3 {
            let base = plane * planeBytes
            for i in 0..<planeBytes { rows[i * 3 + plane] = plain[base + i] }
        }
        // Then the four buses' power, each `count` float32s.
        var power: [[Float]] = []
        var at = 3 * planeBytes
        for _ in 0..<4 {
            var bus = [Float](repeating: 0, count: count)
            for s in 0..<count {
                let bits = UInt32(plain[at]) | UInt32(plain[at + 1]) << 8 | UInt32(plain[at + 2]) << 16 | UInt32(plain[at + 3]) << 24
                bus[s] = Float(bitPattern: bits)
                at += 4
            }
            power.append(bus)
        }
        return MaskBlock(firstSlice: first, sliceCount: count, bins: bins, rows: rows, power: power)
    }

    // The slice whose window ends at song frame `frame`: frame / hop (for frame a multiple of hop).
    static func slice(endingAt frame: Int, hop: Int) -> Int {
        hop > 0 ? frame / hop : 0
    }

    // The same for a frame that is not a multiple of hop: the nearest slice (at most half a hop, 6 ms, off), or -1
    // before the song. Examples: (1024, 512) is 2; (1279, 512) is 2; (1280, 512) is 3; (-300, 512) is -1.
    static func nearestSlice(endingAt frame: Int, hop: Int) -> Int {
        guard hop > 0, frame >= 0 else { return -1 }
        return (frame + hop / 2) / hop
    }
}

// Works out masks for one rate from masks made for another: each wanted (moment, pitch) point is read from the
// source grid, mixing the two nearest slices and the two nearest bins.
// A class only so that MaskFile can hold one that itself holds a MaskFile. Nothing in it changes.
private final class MaskRateChange: Sendable {
    private let source: MaskFile
    private let rate: Int
    private let size: Int
    private let hop: Int

    init(source: MaskFile, rate: Int, size: Int, hop: Int) {
        self.source = source
        self.rate = rate
        self.size = size
        self.hop = hop
    }

    // Where the middle of wanted slice `s` falls among the source's slices. Slice s covers frames
    // s * hop - size ..< s * hop, so its middle is at frame s * hop - size / 2.
    private func sourceSlice(_ s: Int) -> Double {
        let seconds = (Double(s * hop) - Double(size) / 2) / Double(rate)
        let at = (seconds * Double(source.rate) + Double(source.size) / 2) / Double(source.hop)
        return min(max(at, 0), Double(source.totalSlices - 1))
    }

    // Where the pitch of wanted bin `k` falls among the source's bins (above its top: the top bin).
    private func sourceBin(_ k: Int) -> Double {
        let hertz = Double(k) * Double(rate) / Double(size)
        return min(hertz * Double(source.size) / Double(source.rate), Double(source.bins - 1))
    }

    func block(firstSlice: Int, sliceCount: Int, bins: Int) throws -> MaskBlock {
        // The source blocks this stretch touches.
        let lowest = Int(sourceSlice(firstSlice))
        let highest = min(Int(sourceSlice(firstSlice + sliceCount - 1)) + 1, source.totalSlices - 1)
        guard let from = source.blockIndex(forSlice: lowest), let to = source.blockIndex(forSlice: highest) else {
            throw MaskFileError.damaged
        }
        let parts = try (from...to).map { try source.decodeBlock($0) }
        func part(_ slice: Int) -> Int { (source.blockIndex(forSlice: slice) ?? from) - from }

        let width = source.bins * 3
        let binAt = (0..<bins).map { Int(sourceBin($0)) * 3 }
        let binMix = (0..<bins).map { Float(sourceBin($0) - Double(Int(sourceBin($0)))) }
        var rows = [UInt8](repeating: 0, count: sliceCount * bins * 3)
        var power = [[Float]](repeating: [Float](repeating: 0, count: sliceCount), count: 4)
        var mixed = [Float](repeating: 0, count: width + 3)   // one slice, between two source slices; 3 spare
        for i in 0..<sliceCount {
            let at = sourceSlice(firstSlice + i)
            let a = Int(at), b = min(a + 1, source.totalSlices - 1)
            let mix = Float(at - Double(a))
            let partA = parts[part(a)], partB = parts[part(b)]
            let rowA = a - partA.firstSlice, rowB = b - partB.firstSlice
            partA.rows.withUnsafeBufferPointer { ra in
                partB.rows.withUnsafeBufferPointer { rb in
                    for n in 0..<width {
                        let x = Float(ra[rowA * width + n])
                        mixed[n] = x + (Float(rb[rowB * width + n]) - x) * mix
                    }
                }
            }
            // The top bin has no neighbour above: it stands in for it.
            for n in 0..<3 { mixed[width + n] = mixed[width - 3 + n] }
            let out = i * bins * 3
            for k in 0..<bins {
                for n in 0..<3 {
                    let x = mixed[binAt[k] + n]
                    rows[out + k * 3 + n] = UInt8(min(max(x + (mixed[binAt[k] + 3 + n] - x) * binMix[k] + 0.5, 0), 255))
                }
            }
            for bus in 0..<4 {
                let x = partA.power[bus][rowA]
                power[bus][i] = x + (partB.power[bus][rowB] - x) * mix
            }
        }
        return MaskBlock(firstSlice: firstSlice, sliceCount: sliceCount, bins: bins, rows: rows, power: power)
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
        let other = Float(max(0, 255 - Int(d) - Int(b) - Int(v)))
        return (drums * Float(d) + bass * Float(b) + voice * Float(v) + self.other * other) / 255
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
    // Slices before this one have no row: after a blend or a gapless join the item starts with two songs mixed
    // together, and this song's masks do not fit that part, so it plays unchanged.
    var firstAllowed = 0

    // The first slice whose whole window (`size` frames, ending on frame slice * hop) lies at or after `frame`.
    // Examples: (0, 2048, 512) is 0; (1, 2048, 512) is 5; (5120, 2048, 512) is 14.
    static func firstSlice(notBefore frame: Int, size: Int, hop: Int) -> Int {
        guard frame > 0, hop > 0 else { return 0 }
        return (frame + size + hop - 1) / hop
    }

    // The `bins * 3` bytes for `slice`, or nil when neither span holds it (or `bins` does not match).
    func row(slice: Int, bins wanted: Int) -> UnsafePointer<UInt8>? {
        guard wanted == bins, wanted > 0, slice >= firstAllowed else { return nil }
        // No array here: this runs on the audio thread.
        if let rows = current.rows, slice >= current.firstSlice, slice < current.firstSlice + current.sliceCount {
            return rows + (slice - current.firstSlice) * bins * 3
        }
        if let rows = next.rows, slice >= next.firstSlice, slice < next.firstSlice + next.sliceCount {
            return rows + (slice - next.firstSlice) * bins * 3
        }
        return nil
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

    // Everything below is allocated once in `init` and freed in `deallocate`.
    private let forward: vDSP_DFT_Setup?
    private let inverse: vDSP_DFT_Setup?
    private let window: UnsafeMutablePointer<Float>     // Hann window, `size` long
    private let ringL: UnsafeMutablePointer<Float>      // the last `size` input frames (also the dry delay line)
    private let ringR: UnsafeMutablePointer<Float>
    private let accL: UnsafeMutablePointer<Float>       // overlap-add sums for the next `size` output frames
    private let accR: UnsafeMutablePointer<Float>
    private let inRe: UnsafeMutablePointer<Float>
    private let inIm: UnsafeMutablePointer<Float>
    private let specRe: UnsafeMutablePointer<Float>
    private let specIm: UnsafeMutablePointer<Float>
    private let outRe: UnsafeMutablePointer<Float>
    private let outIm: UnsafeMutablePointer<Float>
    // Counters: [0] ring position (oldest input), [1] next output slot in acc, [2] frames since reset,
    // [3] frames-since-reset from which the overlap-add is complete (Int.max = not yet),
    // [4] song frame expected next, [5] 1 once [4] has been set, [6] frames left of the fade from the direct
    // sound to the delayed one.
    private let state: UnsafeMutablePointer<Int>
    // Stage tables: per stem (voice, drums, bass, other) four arrays of `bins` floats (left re/im, right re/im),
    // at offset (stem * 4 + part) * bins.
    private let stageTable: UnsafeMutablePointer<Float>
    // Stage cache: [0...3] the angle each stem's table was made for, [4] the sample rate, [5] 1 once filled.
    private let stageCache: UnsafeMutablePointer<Double>
    // Lean in to solo: the gains in use now (one value), gliding toward LeanMath.targets window by window.
    private let leanGains: UnsafeMutablePointer<LeanGains>

    // True while a lean gain is not exactly 1. The tap then runs the peak limiter, because a lifted part can go
    // over full scale.
    var leaning: Bool { leanGains.pointee != .one }

    init(size: Int, hop: Int) {
        self.size = size
        self.hop = hop
        self.bins = size / 2 + 1
        forward = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD)
        inverse = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .INVERSE)
        func make() -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: size)
            p.initialize(repeating: 0, count: size)
            return p
        }
        window = make()
        ringL = make(); ringR = make()
        accL = make(); accR = make()
        inRe = make(); inIm = make()
        specRe = make(); specIm = make()
        outRe = make(); outIm = make()
        state = UnsafeMutablePointer<Int>.allocate(capacity: 7)
        state.initialize(repeating: 0, count: 7)
        stageTable = UnsafeMutablePointer<Float>.allocate(capacity: 16 * (size / 2 + 1))
        stageTable.initialize(repeating: 0, count: 16 * (size / 2 + 1))
        stageCache = UnsafeMutablePointer<Double>.allocate(capacity: 6)
        stageCache.initialize(repeating: 0, count: 6)
        leanGains = UnsafeMutablePointer<LeanGains>.allocate(capacity: 1)
        leanGains.initialize(to: .one)
        state[3] = Int.max
        for n in 0..<size {
            window[n] = Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double(n) / Double(size)))
        }
    }

    func deallocate() {
        if let forward { vDSP_DFT_DestroySetup(forward) }
        if let inverse { vDSP_DFT_DestroySetup(inverse) }
        for p in [window, ringL, ringR, accL, accR, inRe, inIm, specRe, specIm, outRe, outIm] {
            p.deallocate()
        }
        state.deallocate()
        stageTable.deallocate()
        stageCache.deallocate()
        leanGains.deallocate()
    }

    // Forget the history (after a seek or a new song). The next `latency` frames come out as the plain
    // input, delayed, so a reset never makes a gap of silence.
    func reset() {
        accL.update(repeating: 0, count: size)
        accR.update(repeating: 0, count: size)
        state[2] = 0
        state[3] = Int.max
        state[6] = 0
    }

    // A reset that also clears the remembered sound: the next `latency` frames come out silent instead of as the old
    // sound. For starting on a jump, where the old sound has already been heard. No allocation.
    func forget() {
        reset()
        ringL.update(repeating: 0, count: size)
        ringR.update(repeating: 0, count: size)
    }

    // True once the last `size` frames of the song are in memory, so `process` can start without a hole.
    var filled: Bool { state[2] >= size }
    private var entryFrames: Int { size / 2 }

    // The mixer is not in use: remembers the sound and leaves it alone. When `process` then takes over it has the
    // last moment of the song and fades over to it, instead of starting with `latency` frames of silence.
    func feed(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int, songFrame: Int) {
        guard frames > 0, size > 0 else { return }
        if state[3] != Int.max || state[6] != 0 || (state[5] == 1 && state[4] != songFrame) { reset() }
        var pos = state[0]
        for i in 0..<frames {
            ringL[pos] = left[i]
            ringR[pos] = right[i]
            pos = pos + 1 >= size ? 0 : pos + 1
        }
        state[0] = pos
        state[1] = (state[1] + frames) % size
        state[2] = min(state[2] + frames, size)
        state[4] = songFrame + frames
        state[5] = 1
    }

    // Call right before the first `process` after `feed`: the direct sound fades into the delayed one.
    func fadeFromDirect() {
        state[6] = entryFrames
    }

    private func stageAngle(_ a: (Float, Float, Float, Float), _ s: Int) -> Float {
        s == 0 ? a.0 : (s == 1 ? a.1 : (s == 2 ? a.2 : a.3))
    }

    // Refills one stem's table for `angle` and remembers the angle.
    private func fillTable(_ s: Int, angle: Float, stage: StageInput) {
        let base = stageTable + s * 4 * bins
        StageMath.fillResponse(angle: angle, sampleRate: stage.sampleRate, size: size,
                               leftRe: base, leftIm: base + bins,
                               rightRe: base + 2 * bins, rightIm: base + 3 * bins)
        stageCache[s] = Double(angle)
    }

    // Stage path for one window: refill any stem table whose angle moved, then for every bin build the mid
    // signal, weight it per stem by its mask and level, and give each ear its own response. Audio thread:
    // no allocation.
    private func placeStems(row: UnsafePointer<UInt8>, levels: StemLevels, stage: StageInput) {
        let angles = (stage.voice, stage.drums, stage.bass, stage.other)
        if stageCache[5] != 1 || stageCache[4] != stage.sampleRate {
            // First use or a new sample rate: make all four tables now.
            for s in 0..<4 { fillTable(s, angle: stageAngle(angles, s), stage: stage) }
            stageCache[5] = 1
        } else {
            // Later: refill only the stem that has moved the most (and more than 0.25 degrees), one per
            // window, so a fast head turn never costs four table fills in a single audio callback.
            var worst = -1
            var worstMove: Float = 0.25
            for s in 0..<4 {
                // Angular distance on the circle, so 179 -> -179 counts as a small move.
                let moved = abs(StageMath.wrap(stageAngle(angles, s) - Float(stageCache[s])))
                if moved > worstMove { worstMove = moved; worst = s }
            }
            if worst >= 0 { fillTable(worst, angle: stageAngle(angles, worst), stage: stage) }
        }
        stageCache[4] = stage.sampleRate
        let t0 = stageTable, t1 = stageTable + 4 * bins, t2 = stageTable + 8 * bins, t3 = stageTable + 12 * bins
        // Lean in: one small step per window (hop frames) toward the gains for this head angle. Times 1 changes nothing.
        let lean = LeanMath.smooth(current: leanGains.pointee, target: LeanMath.targets(stage: stage, levels: levels),
                                   dt: stage.sampleRate > 0 ? Float(Double(hop) / stage.sampleRate) : 0)
        leanGains.pointee = lean
        let lv0 = levels.voice / 255 * lean.voice, lv1 = levels.drums / 255 * lean.drums
        let lv2 = levels.bass / 255 * lean.bass, lv3 = levels.other / 255 * lean.other
        for k in 0...(size / 2) {
            let m = (size - k) % size
            let u = StageMath.unpack(a: specRe[k], b: specIm[k], c: specRe[m], d: specIm[m])
            let midRe = (u.lRe + u.rRe) / 2
            let midIm = (u.lIm + u.rIm) / 2
            let d = Int(row[k * 3]), b = Int(row[k * 3 + 1]), v = Int(row[k * 3 + 2])
            // Stem order matches the tables: voice, drums, bass, other.
            let w0 = lv0 * Float(v), w1 = lv1 * Float(d), w2 = lv2 * Float(b), w3 = lv3 * Float(max(0, 255 - d - b - v))
            // Each ear's response is the weighted sum of the four stems' responses; then one multiply by mid.
            let hlRe = w0 * t0[k] + w1 * t1[k] + w2 * t2[k] + w3 * t3[k]
            let hlIm = w0 * t0[bins + k] + w1 * t1[bins + k] + w2 * t2[bins + k] + w3 * t3[bins + k]
            let hrRe = w0 * t0[2 * bins + k] + w1 * t1[2 * bins + k] + w2 * t2[2 * bins + k] + w3 * t3[2 * bins + k]
            let hrIm = w0 * t0[3 * bins + k] + w1 * t1[3 * bins + k] + w2 * t2[3 * bins + k] + w3 * t3[3 * bins + k]
            let lRe = hlRe * midRe - hlIm * midIm
            let lIm = hlRe * midIm + hlIm * midRe
            let rRe = hrRe * midRe - hrIm * midIm
            let rIm = hrRe * midIm + hrIm * midRe
            let y = StageMath.pack(lRe: lRe, lIm: lIm, rRe: rRe, rIm: rIm)
            specRe[k] = y.re
            specIm[k] = y.im
            if m != k {
                specRe[m] = y.mirrorRe
                specIm[m] = y.mirrorIm
            }
        }
    }

    // One window: the last `size` input frames, scaled bin by bin, added into the output sums.
    // `slice` is the mask slice that belongs to it.
    private func runWindow(slice: Int, levels: StemLevels, window mask: StemMaskWindow, stage: StageInput) {
        guard let forward, let inverse else { return }
        let ringPos = state[0]
        for n in 0..<size {
            var at = ringPos + n
            if at >= size { at -= size }
            inRe[n] = ringL[at] * window[n]
            inIm[n] = ringR[at] * window[n]
        }
        vDSP_DFT_Execute(forward, inRe, inIm, specRe, specIm)
        let row = mask.row(slice: slice, bins: bins)
        if stage.on, let row {
            placeStems(row: row, levels: levels, stage: stage)
        } else if let row {
            leanGains.pointee = .one    // Stage is off: the next time it comes on, lean starts from normal
            for k in 0...(size / 2) {
                let gain = levels.gain(drums: row[k * 3], bass: row[k * 3 + 1], voice: row[k * 3 + 2])
                specRe[k] *= gain
                specIm[k] *= gain
                let mirror = (size - k) % size
                if mirror != k {
                    specRe[mirror] *= gain
                    specIm[mirror] *= gain
                }
            }
        }
        vDSP_DFT_Execute(inverse, specRe, specIm, outRe, outIm)
        let scale = 1 / (Float(size) * 1.5)
        var slot = state[1]
        for n in 0..<size {
            let w = window[n] * scale
            accL[slot] += outRe[n] * w
            accR[slot] += outIm[n] * w
            slot += 1
            if slot >= size { slot = 0 }
        }
    }

    // Runs `frames` frames of `left`/`right` through the mixer, in place. `songFrame` is the song frame of
    // buffer frame 0; if it is not where the last call ended, this resets first. Windows end on song
    // frames that are multiples of `hop`, so the window ending at frame `s * hop` uses mask slice `s`.
    // `stage` (StemStageMath.swift): when on, each stem is placed around the head; when off, this is
    // today's path bit for bit.
    // `maskOffset`: after a blend or a gapless join the player counts from the start of the joined file, not of the
    // song: `songFrame` is then the file's frame and this is what to add to find the song's. It becomes known while
    // the item already runs, so it only picks the mask slice and never moves the windows (that would be a click).
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int,
                 songFrame: Int, maskOffset: Int = 0, levels: StemLevels, window mask: StemMaskWindow,
                 stage: StageInput = .off) {
        guard frames > 0, size > 0, hop > 0 else { return }
        if state[5] == 1 && state[4] != songFrame { reset() }
        for i in 0..<frames {
            let frame = songFrame + i
            // A window ends here: all `size` frames before this one are new enough to use.
            if frame % hop == 0 && state[2] >= size {
                runWindow(slice: MaskFile.nearestSlice(endingAt: frame + maskOffset, hop: hop), levels: levels, window: mask, stage: stage)
                if state[3] == Int.max { state[3] = state[2] + size - hop }
            }
            let pos = state[0]
            let slot = state[1]
            let dryL = ringL[pos]
            let dryR = ringR[pos]
            let directL = left[i]
            let directR = right[i]
            ringL[pos] = directL
            ringR[pos] = directR
            if state[2] >= state[3] {
                left[i] = accL[slot]
                right[i] = accR[slot]
            } else {
                left[i] = dryL
                right[i] = dryR
            }
            if state[6] > 0 {
                let direct = Float(state[6]) / Float(entryFrames)
                left[i] += (directL - left[i]) * direct
                right[i] += (directR - right[i]) * direct
                state[6] -= 1
            }
            accL[slot] = 0
            accR[slot] = 0
            state[0] = pos + 1 >= size ? 0 : pos + 1
            state[1] = slot + 1 >= size ? 0 : slot + 1
            if state[2] < Int.max - 1 { state[2] += 1 }
        }
        state[4] = songFrame + frames
        state[5] = 1
    }
}
