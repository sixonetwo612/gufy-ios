import XCTest
import AVFoundation
import Accelerate
import MediaToolbox
@testable import GufyPlayer

// MEASUREMENT ONLY. Finds where a known test signal sits when this phone decodes it, for MP3, M4A and FLAC.
// Every result line starts with "DECODETIMING|" so it can be grepped from the run log.
//
// How a number is read: "d" is how many samples later in the ORIGINAL the sound is that this
// decoder shows at a given spot. offset_ms = -d / rate * 1000; positive means this decoder plays the
// sound LATER than the original signal's own timeline. The same measure was taken on ffmpeg's decode
// (the reference) outside this test; the difference is what matters.
final class DecodeTimingTests: XCTestCase {
    static let files: [(label: String, name: String, ext: String)] = [
        ("mp3_xing", "decodetiming_mp3_xing", "mp3"),
        ("mp3_cbr_noxing", "decodetiming_mp3_cbr", "mp3"),
        ("mp3_vbr_noxing", "decodetiming_mp3_vbr", "mp3"),
        ("mp3_pipe_id3", "decodetiming_mp3_pipe", "mp3"),
        ("m4a", "decodetiming_m4a", "m4a"),
        ("flac", "decodetiming_flac", "flac"),
    ]
    static let rate = 44100

    // MARK: helpers

    private func resource(_ name: String, _ ext: String) throws -> URL {
        let bundle = Bundle(for: DecodeTimingTests.self)
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        if let all = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
           let url = all.first(where: { $0.deletingPathExtension().lastPathComponent == name }) { return url }
        throw XCTSkip("missing resource \(name).\(ext)")
    }

    // The original signal (left channel), 44.1 kHz.
    private lazy var original: [Float] = {
        let url = try! resource("decodetiming_orig", "wav")
        let file = try! AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try! file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }()

    // x[i] shows the sound that sits at original[base + i + d]. Returns d (samples), searched within +-maxLag.
    // Compares a window of x (x[from ..< from+length]) against the original, normalised by energy.
    private func lag(_ x: [Float], base: Int, from: Int = 0, length: Int = 44100, maxLag: Int = 11025) -> Int? {
        guard from >= 0, from + length <= x.count else { return nil }
        let w = Array(x[from ..< from + length])
        let lo = base + from - maxLag
        let count = length + 2 * maxLag
        var seg = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let k = lo + i
            if k >= 0 && k < original.count { seg[i] = original[k] }
        }
        var best = -Float.greatestFiniteMagnitude
        var bestK = 0
        // Running energy of the original window, so loud parts do not win by size alone.
        var energy: Float = 0
        vDSP_svesq(seg, 1, &energy, vDSP_Length(length))
        for k in 0...(2 * maxLag) {
            if k > 0 {
                let out = seg[k - 1], inn = seg[k + length - 1]
                energy += inn * inn - out * out
            }
            var dot: Float = 0
            seg.withUnsafeBufferPointer { p in
                vDSP_dotpr(p.baseAddress! + k, 1, w, 1, &dot, vDSP_Length(length))
            }
            let score = dot / max(energy, 1e-9).squareRoot()
            if score > best { best = score; bestK = k }
        }
        return bestK - maxLag
    }

    private func emit(_ method: String, _ file: String, _ window: String, _ d: Int?, extra: String = "") {
        if let d = d {
            let ms = -Double(d) / Double(Self.rate) * 1000
            print("DECODETIMING|method=\(method)|file=\(file)|window=\(window)|d=\(d)|offset_ms=\(String(format: "%.3f", ms))\(extra.isEmpty ? "" : "|" + extra)")
        } else {
            print("DECODETIMING|method=\(method)|file=\(file)|window=\(window)|d=NONE\(extra.isEmpty ? "" : "|" + extra)")
        }
    }

    // MARK: (a) AVAudioFile

    func testAudioFile() throws {
        var control: [String] = []
        for f in Self.files {
            let url = try resource(f.name, f.ext)
            let file = try AVAudioFile(forReading: url)
            let fmt = file.processingFormat
            print("DECODETIMING|info|file=\(f.label)|length=\(file.length)|rate=\(fmt.sampleRate)|channels=\(fmt.channelCount)|lengthMinusOriginal=\(file.length - Int64(original.count))")
            // 1. read from frame 0, to the end, in pieces
            var all = [Float]()
            let chunk: AVAudioFrameCount = 16384
            let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk)!
            while true {
                do { try file.read(into: buffer, frameCount: chunk) } catch { print("DECODETIMING|note|file=\(f.label)|readEnded=\(error)"); break }
                if buffer.frameLength == 0 { break }
                all.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
            }
            print("DECODETIMING|info|file=\(f.label)|framesReadFromZero=\(all.count)")
            var fromZero: Int?
            for (name, sec) in [("0s", 0.0), ("1s", 1.0), ("6s", 6.0), ("12s", 12.0), ("18s", 17.5)] {
                let d = lag(all, base: 0, from: Int(sec * 44100))
                emit("a_audiofile_from0", f.label, name, d)
                if name == "0s" { fromZero = d }
            }
            // 2. framePosition = 12 s, then read 1.5 s (what FlatBlendFile does)
            let file2 = try AVAudioFile(forReading: url)
            file2.framePosition = 12 * 44100
            let b2 = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 66150)!
            try file2.read(into: b2, frameCount: 66150)
            let seg = Array(UnsafeBufferPointer(start: b2.floatChannelData![0], count: Int(b2.frameLength)))
            let dSeek = lag(seg, base: 12 * 44100)
            emit("a_audiofile_seek12", f.label, "12s", dSeek, extra: "framePositionAfter=\(file2.framePosition)")
            if f.label == "flac" { control.append("a_from0=\(fromZero.map(String.init) ?? "nil") a_seek12=\(dSeek.map(String.init) ?? "nil")") }
        }
        print("DECODETIMING|control_flac_a|\(control.joined(separator: " "))")
    }

    // MARK: (b) AVAssetReader

    private func readAsset(_ url: URL, startSec: Double, seconds: Double) async throws -> (samples: [Float], firstPTS: Double?, firstCount: Int) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw XCTSkip("no track") }
        let descs = try await track.load(.formatDescriptions)
        let basic = CMAudioFormatDescriptionGetStreamBasicDescription(descs[0])!.pointee
        let rate = Int(basic.mSampleRate)
        let channels = max(Int(basic.mChannelsPerFrame), 1)
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                                       AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(startSec * Double(rate)), timescale: CMTimeScale(rate)),
                                       duration: CMTime(value: CMTimeValue(seconds * Double(rate)), timescale: CMTimeScale(rate)))
        guard reader.startReading() else { throw XCTSkip("startReading failed \(String(describing: reader.error))") }
        var out = [Float]()
        var firstPTS: Double?
        var firstCount = 0
        while let sb = output.copyNextSampleBuffer() {
            if firstPTS == nil {
                firstPTS = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                firstCount = CMSampleBufferGetNumSamples(sb)
            }
            guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var tmp = [Float](repeating: 0, count: bytes / 4)
            _ = tmp.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!) }
            var i = 0
            while i + channels <= tmp.count { out.append(tmp[i]); i += channels }   // channel 0 only
        }
        reader.cancelReading()
        return (out, firstPTS, firstCount)
    }

    func testAssetReader() async throws {
        var control: [String] = []
        for f in Self.files {
            let url = try resource(f.name, f.ext)
            for start in [0.0, 12.0] {
                let r = try await readAsset(url, startSec: start, seconds: 3)
                let nominal = Int(start * 44100)
                // As SongReader does: the first sample is taken to be exactly at `start`.
                let dAssumed = lag(r.samples, base: nominal)
                emit("b_assetreader_t\(Int(start))_assumedStart", f.label, "first1s", dAssumed,
                     extra: "firstPTS=\(r.firstPTS.map { String(format: "%.6f", $0) } ?? "nil")|firstBufferSamples=\(r.firstCount)|samples=\(r.samples.count)")
                // Placing the first sample at its own reported time stamp instead.
                if let pts = r.firstPTS {
                    let base = Int((pts * 44100).rounded())
                    emit("b_assetreader_t\(Int(start))_byPTS", f.label, "first1s", lag(r.samples, base: base))
                }
                if f.label == "flac" { control.append("b_t\(Int(start))=\(dAssumed.map(String.init) ?? "nil")") }
            }
        }
        print("DECODETIMING|control_flac_b|\(control.joined(separator: " "))")
    }

    // MARK: (c) AVPlayer through an MTAudioProcessingTap

    final class TapRecorder {
        let lock = NSLock()
        var chunks: [(start: Double, startValue: Int64, timescale: Int32, frames: Int, samples: [Float])] = []
        var rate = 44100.0
        var channels = 2
        var interleaved = false
        var isFloat = true
        var bits = 32
        var prepared = false
        var errors: [String] = []
    }

    private func makeTap(_ rec: TapRecorder) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(rec).toOpaque(),
            init: { _, clientInfo, tapStorageOut in tapStorageOut.pointee = clientInfo },
            finalize: { tap in Unmanaged<TapRecorder>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, asbd in
                let rec = Unmanaged<TapRecorder>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let a = asbd.pointee
                rec.rate = a.mSampleRate
                rec.channels = Int(a.mChannelsPerFrame)
                rec.interleaved = (a.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
                rec.isFloat = (a.mFormatFlags & kAudioFormatFlagIsFloat) != 0
                rec.bits = Int(a.mBitsPerChannel)
                rec.prepared = true
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let rec = Unmanaged<TapRecorder>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                var range = CMTimeRange()
                let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, &range, numberFramesOut)
                if status != noErr { return }
                let n = numberFramesOut.pointee
                let list = UnsafeMutableAudioBufferListPointer(bufferListInOut)
                guard n > 0, list.count > 0, let data = list[0].mData else { return }
                var samples = [Float](repeating: 0, count: n)
                if rec.isFloat && rec.bits == 32 {
                    let p = data.assumingMemoryBound(to: Float.self)
                    let stride = rec.interleaved ? max(rec.channels, 1) : 1
                    for i in 0..<n { samples[i] = p[i * stride] }
                } else if rec.bits == 16 {
                    let p = data.assumingMemoryBound(to: Int16.self)
                    let stride = rec.interleaved ? max(rec.channels, 1) : 1
                    for i in 0..<n { samples[i] = Float(p[i * stride]) / 32768 }
                }
                rec.lock.lock()
                rec.chunks.append((range.start.seconds, range.start.value, range.start.timescale, n, samples))
                rec.lock.unlock()
            })
        var tap: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap = tap else { return nil }
        return tap.takeRetainedValue()
    }

    private func runTap(precise: Bool) async throws {
        let tag = precise ? "c_tap_precise" : "c_tap_plain"
        var control: [String] = []
        for f in Self.files {
            let url = try resource(f.name, f.ext)
            for start in [0.0, 12.0] {
                let item: AVPlayerItem
                if precise {
                    item = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
                } else {
                    item = AVPlayerItem(url: url)
                }
                let rec = TapRecorder()
                guard let tap = makeTap(rec) else { print("DECODETIMING|\(tag)|file=\(f.label)|TAP_CREATE_FAILED"); continue }
                guard let track = try await item.asset.loadTracks(withMediaType: .audio).first else { continue }
                let params = AVMutableAudioMixInputParameters(track: track)
                params.audioTapProcessor = tap
                let mix = AVMutableAudioMix()
                mix.inputParameters = [params]
                item.audioMix = mix
                let player = AVPlayer(playerItem: item)
                var waited = 0.0
                while item.status == .unknown && waited < 10 { try await Task.sleep(nanoseconds: 100_000_000); waited += 0.1 }
                if item.status != .readyToPlay { print("DECODETIMING|\(tag)|file=\(f.label)|start=\(Int(start))|ITEM_NOT_READY|status=\(item.status.rawValue)|error=\(String(describing: item.error))"); continue }
                if start > 0 {
                    _ = await player.seek(to: CMTime(seconds: start, preferredTimescale: 44100), toleranceBefore: .zero, toleranceAfter: .zero)
                }
                player.play()
                waited = 0
                // Wait for about 3.5 s of audio to arrive (at most 12 s of real time).
                while waited < 12 {
                    try await Task.sleep(nanoseconds: 200_000_000); waited += 0.2
                    rec.lock.lock(); let total = rec.chunks.reduce(0) { $0 + $1.frames }; rec.lock.unlock()
                    if total >= Int(3.5 * rec.rate) { break }
                }
                player.pause()
                rec.lock.lock(); let chunks = rec.chunks; rec.lock.unlock()
                guard let first = chunks.first else {
                    print("DECODETIMING|\(tag)|file=\(f.label)|start=\(Int(start))|TAP_NO_DATA|prepared=\(rec.prepared)|rate=\(player.rate)|time=\(player.currentTime().seconds)|status=\(item.status.rawValue)")
                    continue
                }
                let rate = rec.rate
                let firstDesc = chunks.prefix(4).map { String(format: "%.5f/%d", $0.start, $0.frames) }.joined(separator: ",")
                print("DECODETIMING|info|\(tag)|file=\(f.label)|start=\(Int(start))|tapRate=\(rate)|tapChannels=\(rec.channels)|interleaved=\(rec.interleaved)|float=\(rec.isFloat)|chunks=\(chunks.count)|firstChunks(start/frames)=\(firstDesc)")
                // Lay the callbacks out on the timeline they report (exact value/timescale -> sample index).
                func index(_ c: (start: Double, startValue: Int64, timescale: Int32, frames: Int, samples: [Float])) -> Int {
                    Int((Double(c.startValue) / Double(c.timescale) * rate).rounded())
                }
                let firstIdx = index(first)
                var line = [Float]()
                var gaps = 0, overlaps = 0
                var expectedNext = firstIdx
                for c in chunks {
                    let i = index(c)
                    if i != expectedNext {
                        if i > expectedNext { gaps += 1 } else { overlaps += 1 }
                        // Pad with zeros for a gap; for an overlap just restart at the reported place.
                        if i > expectedNext { line.append(contentsOf: [Float](repeating: 0, count: i - expectedNext)) }
                        else if i - firstIdx >= 0 { line.removeLast(min(line.count, expectedNext - i)) }
                    }
                    line.append(contentsOf: c.samples)
                    expectedNext = i + c.samples.count
                }
                if abs(rate - 44100) > 1 { print("DECODETIMING|note|\(tag)|file=\(f.label)|tapRateNot44100"); }
                var dHead: Int?
                for (name, off) in [("head", 0), ("plus1s", 44100), ("plus2s", 88200)] {
                    let d = lag(line, base: firstIdx, from: off)
                    emit("\(tag)_t\(Int(start))", f.label, name, d, extra: "firstReportedSec=\(String(format: "%.5f", first.start))|gaps=\(gaps)|overlaps=\(overlaps)")
                    if name == "head" { dHead = d }
                }
                if f.label == "flac" { control.append("t\(Int(start))=\(dHead.map(String.init) ?? "nil")") }
            }
        }
        print("DECODETIMING|control_flac_\(tag)|\(control.joined(separator: " "))")
    }

    func testTapPlain() async throws { try await runTap(precise: false) }
    func testTapPrecise() async throws { try await runTap(precise: true) }
}
