import XCTest
import AVFoundation
import Accelerate
@testable import GufyPlayer

// Proves the join alignment. The test files are one known signal (decodetiming_orig.wav) encoded as MP3 (with
// and without a Xing/LAME header), M4A and FLAC. A blend positioned by ffmpeg's timing has the original
// signal's own timeline, so its edges are cut straight from the original. After alignment the join must sit
// on the same sound in the phone's decode of each file, to within 1 ms.
final class JoinAlignTests: XCTestCase {
    // label, file, extension, how far (ms) this phone's decode is expected to place the sound compared with ffmpeg's
    // (measured on branch decode-timing). ffmpeg does not trim a headerless MP3's 1105 frames of encoder and decoder
    // delay, so the server's timeline has its sound 1105 frames LATE; Apple trims 529 of them (-12 ms vs ffmpeg).
    static let files: [(String, String, String, Double)] = [
        ("mp3_cbr_noxing", "decodetiming_mp3_cbr", "mp3", -12.0),
        ("mp3_vbr_noxing", "decodetiming_mp3_vbr", "mp3", -12.0),
        ("mp3_pipe", "decodetiming_mp3_pipe", "mp3", -12.0),
        ("mp3_xing", "decodetiming_mp3_xing", "mp3", 0.0),
        ("m4a", "decodetiming_m4a", "m4a", 0.0),
        ("flac", "decodetiming_flac", "flac", 0.0),
    ]
    static let songRate = 44100

    private func resource(_ name: String, _ ext: String) throws -> URL {
        let bundle = Bundle(for: JoinAlignTests.self)
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        if let all = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
           let url = all.first(where: { $0.deletingPathExtension().lastPathComponent == name }) { return url }
        throw XCTSkip("missing resource \(name).\(ext)")
    }

    // The original signal, one channel, 44.1 kHz.
    private func original() throws -> [Float] {
        let file = try AVAudioFile(forReading: try resource("decodetiming_orig", "wav"))
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    // `count` frames of the original starting at `start` seconds, at `rate` (linear interpolation).
    private func cut(_ orig: [Float], start: Double, count: Int, rate: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let pos = (start + Double(i) / Double(rate)) * Double(Self.songRate)
            let k = Int(pos.rounded(.down))
            let f = Float(pos - Double(k))
            out[i] = orig[k] * (1 - f) + orig[k + 1] * f
        }
        return out
    }

    // How many ms LATER than the original this phone's decode of `url` shows the sound at `at` seconds
    // (negative = earlier). A full-rate search, separate from the code under test.
    private func decodeShiftMs(_ url: URL, orig: [Float], at: Double) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        let maxLag = 1000, length = 22050
        let first = Int(at * 44100) - maxLag
        file.framePosition = AVAudioFramePosition(first)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(length + 2 * maxLag))!
        try file.read(into: buffer, frameCount: AVAudioFrameCount(length + 2 * maxLag))
        let phone = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        XCTAssertGreaterThanOrEqual(phone.count, length + 2 * maxLag)
        // phone[maxLag + i + lag] ~ orig[base + i]: find lag.
        let base = Int(at * 44100)
        let w = Array(orig[base ..< base + length])
        var best = -Float.greatestFiniteMagnitude
        var bestLag = 0
        var energy: Float = 0
        vDSP_svesq(phone, 1, &energy, vDSP_Length(length))
        for k in 0...(2 * maxLag) {
            if k > 0 { let o = phone[k - 1], n = phone[k + length - 1]; energy += n * n - o * o }
            var dot: Float = 0
            phone.withUnsafeBufferPointer { p in vDSP_dotpr(p.baseAddress! + k, 1, w, 1, &dot, vDSP_Length(length)) }
            let score = dot / max(energy, 1e-9).squareRoot()
            if score > best { best = score; bestLag = k - maxLag }
        }
        return Double(bestLag) / 44100 * 1000
    }

    // The blend as the server cuts it: its sound sits `late` seconds after the true signal (ffmpeg's timing).
    private func edges(_ orig: [Float], rate: Int, outStart: Double, inEnd: Double, late: Double) -> BlendEdges {
        let size = rate / 4
        return BlendEdges(rate: rate, outWindow: cut(orig, start: outStart - late, count: size, rate: rate), outStart: outStart,
                          inWindow: cut(orig, start: inEnd - 0.25 - late, count: size, rate: rate), inEnd: inEnd)
    }

    private func splice(rate: Int, outStart: Double, inEnd: Double) -> BlendSplice {
        return BlendSplice(outgoingEnd: outStart + 0.25, fromFrame: rate / 4, toFrame: rate * 10,
                           incomingFrom: inEnd + 0.015, rate: rate)
    }

    // MARK: the joins, per file type

    private func check(rate: Int, only: Set<String>? = nil) throws {
        let orig = try original()
        let outStart = 6.3217, inEnd = 14.2093
        for (label, name, ext, expected) in Self.files where only == nil || only!.contains(label) {
            let url = try resource(name, ext)
            let lateMs = expected < -1 ? 1105.0 / 44100 * 1000 : 0.0
            let before = splice(rate: rate, outStart: outStart, inEnd: inEnd)
            let started = Date()
            let outcome = JoinMeasure.align(splice: before, edges: edges(orig, rate: rate, outStart: outStart, inEnd: inEnd, late: lateMs / 1000),
                                            outgoing: url, incoming: url, channel: 0)
            let took = Date().timeIntervalSince(started) * 1000
            let appliedOut = (outcome.splice.outgoingEnd - before.outgoingEnd) * 1000
            let appliedIn = (outcome.splice.incomingFrom - before.incomingFrom) * 1000
            // What the decode really does at each join (independent measurement).
            // (against the blend's own timeline, which is `lateMs` after the true signal)
            let trueOut = try decodeShiftMs(url, orig: orig, at: outStart + 0.3) - lateMs
            let trueIn = try decodeShiftMs(url, orig: orig, at: inEnd + 0.3) - lateMs
            // The join sits where the blend's sound is: the old song hands over `trueOut` ms later than planned.
            let errBeforeOut = abs(trueOut), errBeforeIn = abs(trueIn)
            let errAfterOut = abs(trueOut - appliedOut), errAfterIn = abs(trueIn - appliedIn)
            print("JOINALIGN|rate=\(rate)|file=\(label)|trueOutMs=\(String(format: "%.3f", trueOut))|trueInMs=\(String(format: "%.3f", trueIn))"
                  + "|appliedOutMs=\(String(format: "%.3f", appliedOut))|appliedInMs=\(String(format: "%.3f", appliedIn))"
                  + "|errBeforeOut=\(String(format: "%.3f", errBeforeOut))|errBeforeIn=\(String(format: "%.3f", errBeforeIn))"
                  + "|errAfterOut=\(String(format: "%.3f", errAfterOut))|errAfterIn=\(String(format: "%.3f", errAfterIn))|tookMs=\(Int(took))")
            XCTAssertNotNil(outcome.outFrames, "\(label): out edge not matched")
            XCTAssertNotNil(outcome.inFrames, "\(label): in edge not matched")
            XCTAssertLessThan(errAfterOut, 1.0, "\(label) old song join")
            XCTAssertLessThan(errAfterIn, 1.0, "\(label) new song join")
            // The measured decode matches what the decode-timing test found.
            XCTAssertEqual(trueOut, expected, accuracy: 1.0, label)
            XCTAssertEqual(trueIn, expected, accuracy: 1.0, label)
        }
    }

    // White noise through 48 kHz resampling and a lossy codec is a harsh case (real music is far smoother), so the
    // bar for "clear" is lowered here; the unclear-match tests below still use the real one.
    func testJoinsAt48k() throws {
        let saved = JoinAlign.minScore
        JoinAlign.minScore = 0.75
        defer { JoinAlign.minScore = saved }
        try check(rate: 48000)
    }
    func testJoinsAt44k() throws { try check(rate: 44100, only: ["mp3_cbr_noxing", "mp3_vbr_noxing", "flac"]) }

    // MARK: unclear matches change nothing

    // Noise that is not in the song at all.
    private func noise(_ n: Int, seed: UInt32) -> [Float] {
        var s = seed
        return (0..<n).map { _ in s = s &* 1664525 &+ 1013904223; return Float(Int32(bitPattern: s)) / Float(Int32.max) * 0.3 }
    }

    func testUnclearMatchLeavesJoinsUnchanged() throws {
        let orig = try original()
        let url = try resource("decodetiming_mp3_cbr", "mp3")
        let rate = 48000
        var e = edges(orig, rate: rate, outStart: 6.3217, inEnd: 14.2093, late: 0)
        e.outWindow = noise(rate / 4, seed: 1)
        e.inWindow = [Float](repeating: 0, count: rate / 4)       // silence
        let plan = splice(rate: rate, outStart: 6.3217, inEnd: 14.2093)
        let outcome = JoinMeasure.align(splice: plan, edges: e, outgoing: url, incoming: url, channel: 0)
        XCTAssertEqual(outcome.splice, plan)
        XCTAssertNil(outcome.outFrames)
        XCTAssertNil(outcome.inFrames)
    }

    func testOneClearEdgeMovesOnlyThatJoin() throws {
        let orig = try original()
        let url = try resource("decodetiming_mp3_cbr", "mp3")
        let rate = 48000
        var e = edges(orig, rate: rate, outStart: 6.3217, inEnd: 14.2093, late: 0)
        e.inWindow = noise(rate / 4, seed: 7)
        let plan = splice(rate: rate, outStart: 6.3217, inEnd: 14.2093)
        let outcome = JoinMeasure.align(splice: plan, edges: e, outgoing: url, incoming: url, channel: 0)
        XCTAssertNotNil(outcome.outFrames)
        XCTAssertNil(outcome.inFrames)
        XCTAssertEqual(outcome.splice.incomingFrom, plan.incomingFrom)
        XCTAssertNotEqual(outcome.splice.outgoingEnd, plan.outgoingEnd)
    }

    func testRepeatingSoundIsNotClear() {
        // A pure tone matches equally well every period: no single place wins.
        let rate = 48000
        let tone = (0..<(rate)).map { Float(sin(2 * Double.pi * 440 * Double($0) / Double(rate)) * 0.5) }
        let window = Array(tone[7200..<(7200 + 12000)])
        XCTAssertNil(JoinAlign.match(window: window, song: tone, before: 7200, after: 7200))
    }

    // MARK: the matcher on its own

    func testMatchFindsKnownShifts() {
        let song = noise(30000, seed: 3)
        for lag in [-529, -40, 0, 1, 529, 6000] {
            let before = 7200, after = 7200
            let window = Array(song[(before + lag + 3000) ..< (before + lag + 3000 + 12000)])
            // The song slice handed over starts 3000 frames before the window's expected start.
            let slice = Array(song[3000 ..< 3000 + before + 12000 + after])
            let m = JoinAlign.match(window: window, song: slice, before: before, after: after)
            XCTAssertEqual(m?.lag, lag)
        }
    }

    // Bass-heavy music: a 50 Hz note that dominates, with quiet wideband detail on top. The bass repeats
    // every 882 frames, so a wrong place one period away looks almost the same (score about 0.94). The old
    // "beat the runner-up by 0.15" rule threw this away; the new rule has to find the exact frame.
    func testBassHeavySoundIsMatchedExactly() {
        let rate = 44100
        var seed: UInt32 = 7
        let song: [Float] = (0..<30000).map { i in
            seed = seed &* 1664525 &+ 1013904223
            let detail = Float(Int32(bitPattern: seed)) / Float(Int32.max) * 0.15
            return 0.5 * Float(sin(2 * Double.pi * 50 * Double(i) / Double(rate))) + detail
        }
        let before = 7200, after = 7200
        let slice = Array(song[3000 ..< 3000 + before + 12000 + after])
        for lag in [-529, 300, 1105] {
            let window = Array(song[(3000 + before + lag) ..< (3000 + before + lag + 12000)])
            let started = Date()
            let m = JoinAlign.match(window: window, song: slice, before: before, after: after)
            let ms = Date().timeIntervalSince(started) * 1000
            print(String(format: "JOINALIGN|match took %.1f ms (lag %d)", ms, lag))
            XCTAssertEqual(m?.lag, lag)
            // The old rule would have refused it: the same note one period away scores within 0.15.
            let rivalStart = 3000 + before + lag + 882
            var dot = 0.0, e1 = 0.0, e2 = 0.0
            for i in 0..<12000 {
                let a = Double(window[i]), b = Double(song[rivalStart + i])
                dot += a * b; e1 += a * a; e2 += b * b
            }
            XCTAssertLessThan((m?.score ?? 0) - dot / (e1 * e2).squareRoot(), JoinAlign.minMargin)
        }
    }

    func testMatchRejectsSilenceAndShortInput() {
        let song = [Float](repeating: 0, count: 40000)
        XCTAssertNil(JoinAlign.match(window: [Float](repeating: 0, count: 12000), song: song, before: 7200, after: 7200))
        XCTAssertNil(JoinAlign.match(window: [1, 2, 3], song: song, before: 10, after: 10))
    }

    // MARK: cutting the edges out of a render

    func testEdgesCutFromRender() {
        let rate = 48000, frames = 60000
        var pcm = Data()
        for i in 0..<frames {
            var l = Float(i), r = Float(i) + 2
            pcm.append(Data(bytes: &l, count: 4)); pcm.append(Data(bytes: &r, count: 4))
        }
        let entry = AutoMixEntry(joinFrames: 1440, resumeFrame: 480000, outStart: 20.0)
        let plan = BlendSplice.make(entry: entry, renderFrames: frames, rate: rate, outgoingDuration: nil, incomingDuration: nil)!
        let e = BlendEdges.make(pcm: pcm, rate: rate, entry: entry, splice: plan)!
        XCTAssertEqual(e.outWindow.count, 12000)
        XCTAssertEqual(e.outWindow[5], 6)                                  // left 5, right 7: their average
        XCTAssertEqual(e.inWindow.count, 12000)
        XCTAssertEqual(e.inWindow[0], Float(frames - 1440 - 12000) + 1)    // first frame of the window
        XCTAssertEqual(e.inEnd, 10.0, accuracy: 1e-9)
        XCTAssertEqual(e.outStart, 20.0)
        // Too short a render holds no windows.
        XCTAssertNil(BlendEdges.make(pcm: Data(count: 8 * 20000), rate: rate, entry: entry, splice: plan))
    }

    func testSpliceMovesByMeasure() {
        let plan = BlendSplice(outgoingEnd: 100.25, fromFrame: 12000, toFrame: 480000, incomingFrom: 50.0, rate: 48000)
        let moved = plan.aligned(outSeconds: -0.012, inSeconds: 0.006)
        XCTAssertEqual(moved.outgoingEnd, 100.238, accuracy: 1e-9)
        XCTAssertEqual(moved.incomingFrom, 50.006, accuracy: 1e-9)
        XCTAssertEqual(moved.blendSeconds, plan.blendSeconds)
    }
}
