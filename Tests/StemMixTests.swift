import XCTest
@testable import GufyPlayer

final class StemLevelsTests: XCTestCase {
    func testGain() {
        XCTAssertEqual(StemLevels.flat.gain(drums: 10, bass: 20, voice: 30), 1, accuracy: 1e-4)
        XCTAssertEqual(StemLevels.noVoice.gain(drums: 0, bass: 0, voice: 255), 0, accuracy: 1e-4)
        XCTAssertEqual(StemLevels.noVoice.gain(drums: 51, bass: 51, voice: 102), 0.6, accuracy: 1e-4)
        XCTAssertEqual(StemLevels.onlyVoice.gain(drums: 0, bass: 0, voice: 255), 1, accuracy: 1e-4)
        XCTAssertEqual(StemLevels.onlyVoice.gain(drums: 51, bass: 51, voice: 102), 0.4, accuracy: 1e-4)
        let half = StemLevels(voice: 0.5, drums: 1, bass: 1, other: 1)
        XCTAssertEqual(half.gain(drums: 0, bass: 0, voice: 255), 0.5, accuracy: 1e-4)
        XCTAssertEqual(StemLevels.noDrums.gain(drums: 255, bass: 0, voice: 0), 0, accuracy: 1e-4)
        let noOther = StemLevels(voice: 1, drums: 1, bass: 1, other: 0)
        XCTAssertEqual(noOther.gain(drums: 0, bass: 0, voice: 0), 0, accuracy: 1e-4)
        XCTAssertTrue(StemLevels.flat.isFlat)
        XCTAssertFalse(StemLevels.noVoice.isFlat)
    }
}

final class StemMaskWindowTests: XCTestCase {
    func testRowLookup() {
        let bins = 5
        let cur = UnsafeMutablePointer<UInt8>.allocate(capacity: 4 * bins * 3)
        let nxt = UnsafeMutablePointer<UInt8>.allocate(capacity: 2 * bins * 3)
        defer { cur.deallocate(); nxt.deallocate() }
        var w = StemMaskWindow()
        w.bins = bins
        w.current = StemMaskSpan(rows: UnsafePointer(cur), firstSlice: 100, sliceCount: 4)
        w.next = StemMaskSpan(rows: UnsafePointer(nxt), firstSlice: 104, sliceCount: 2)
        XCTAssertEqual(w.row(slice: 100, bins: bins), UnsafePointer(cur))
        XCTAssertEqual(w.row(slice: 103, bins: bins), UnsafePointer(cur) + 3 * 5 * 3)
        XCTAssertEqual(w.row(slice: 104, bins: bins), UnsafePointer(nxt))
        XCTAssertEqual(w.row(slice: 105, bins: bins), UnsafePointer(nxt) + 15)
        XCTAssertNil(w.row(slice: 99, bins: bins))
        XCTAssertNil(w.row(slice: 106, bins: bins))
        XCTAssertNil(w.row(slice: 100, bins: 6))
        XCTAssertNil(StemMaskWindow().row(slice: 0, bins: 5))
    }
}

final class StemProcessorTests: XCTestCase {
    private let size = 2048
    private let hop = 512
    private let bins = 1025

    private func inL(_ t: Int) -> Float { Float(sin(2 * Double.pi * 440 * Double(t) / 44100) * 0.5) }
    private func inR(_ t: Int) -> Float { Float(sin(2 * Double.pi * 1000 * Double(t) / 44100) * 0.3) }

    // Feeds input frames [from, to) in uneven chunks; song frame of input t is `songStart + (t - from)`
    // unless a jump is given. Returns the output for each fed frame.
    private func run(_ p: StemProcessor, from: Int, to: Int, songFrame start: Int, levels: StemLevels,
                     window: StemMaskWindow) -> (l: [Float], r: [Float]) {
        let chunks = [333, 1000, 4096, 17, 2048, 511, 700]
        var outL: [Float] = [], outR: [Float] = []
        var t = from
        var song = start
        var i = 0
        while t < to {
            let n = min(chunks[i % chunks.count], to - t)
            i += 1
            var l = (t..<(t + n)).map { inL($0) }
            var r = (t..<(t + n)).map { inR($0) }
            l.withUnsafeMutableBufferPointer { lp in
                r.withUnsafeMutableBufferPointer { rp in
                    p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: n, songFrame: song,
                              levels: levels, window: window)
                }
            }
            outL += l; outR += r
            t += n; song += n
        }
        return (outL, outR)
    }

    // A window of `slices` slices of the same (d, b, v) row, with the memory freed by the caller.
    private func rows(_ slices: Int, _ d: UInt8, _ b: UInt8, _ v: UInt8) -> UnsafeMutablePointer<UInt8> {
        let p = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        for i in 0..<(slices * bins) { p[i * 3] = d; p[i * 3 + 1] = b; p[i * 3 + 2] = v }
        return p
    }

    private func window(_ p: UnsafeMutablePointer<UInt8>, first: Int, count: Int) -> StemMaskWindow {
        var w = StemMaskWindow()
        w.bins = bins
        w.current = StemMaskSpan(rows: UnsafePointer(p), firstSlice: first, sliceCount: count)
        return w
    }

    private func assertDelayed(_ out: (l: [Float], r: [Float]), from: Int, gain: Float = 1, accuracy: Float,
                               file: StaticString = #filePath, line: UInt = #line) {
        for t in from..<out.l.count {
            XCTAssertEqual(out.l[t], gain * inL(t - 2048), accuracy: accuracy, "left \(t)", file: file, line: line)
            XCTAssertEqual(out.r[t], gain * inR(t - 2048), accuracy: accuracy, "right \(t)", file: file, line: line)
            if abs(out.l[t] - gain * inL(t - 2048)) > accuracy { return }
        }
    }

    func testFlatIsExactDelay() {
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        let out = run(p, from: 0, to: 20000, songFrame: 0, levels: .flat, window: StemMaskWindow())
        for t in 0..<2048 { XCTAssertEqual(out.l[t], 0); XCTAssertEqual(out.r[t], 0) }
        assertDelayed(out, from: 2048, accuracy: 1e-4)
    }

    func testFlatWithUnalignedSongFrame() {
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        let out = run(p, from: 0, to: 20000, songFrame: 777, levels: .flat, window: StemMaskWindow())
        for t in 0..<2048 { XCTAssertEqual(out.l[t], 0); XCTAssertEqual(out.r[t], 0) }
        assertDelayed(out, from: 2048, accuracy: 1e-4)
    }

    func testAllZeroMasksSilenceTheSong() {
        let p = StemProcessor(size: size, hop: hop)
        let r = rows(100, 0, 0, 0)
        defer { p.deallocate(); r.deallocate() }
        let silent = StemLevels(voice: 1, drums: 1, bass: 1, other: 0)
        let out = run(p, from: 0, to: 20000, songFrame: 0, levels: silent, window: window(r, first: 0, count: 100))
        for t in (3 * 2048)..<out.l.count {
            XCTAssertLessThan(abs(out.l[t]), 1e-3)
            XCTAssertLessThan(abs(out.r[t]), 1e-3)
        }
    }

    func testVoiceHalved() {
        let p = StemProcessor(size: size, hop: hop)
        let r = rows(100, 0, 0, 255)
        defer { p.deallocate(); r.deallocate() }
        let levels = StemLevels(voice: 0.5, drums: 1, bass: 1, other: 1)
        let out = run(p, from: 0, to: 20000, songFrame: 0, levels: levels, window: window(r, first: 0, count: 100))
        assertDelayed(out, from: 3 * 2048, gain: 0.5, accuracy: 1e-3)
    }

    func testJumpNeverGapsOrOvershoots() {
        let p = StemProcessor(size: size, hop: hop)
        let r = rows(2000, 0, 0, 255)
        defer { p.deallocate(); r.deallocate() }
        let levels = StemLevels(voice: 0.5, drums: 1, bass: 1, other: 1)
        let w = window(r, first: 0, count: 2000)
        _ = run(p, from: 0, to: 10000, songFrame: 0, levels: levels, window: w)
        let out = run(p, from: 10000, to: 10000 + 8192, songFrame: 50000, levels: levels, window: w)
        let peak: Float = 0.5
        for t in 0..<out.l.count { XCTAssertLessThanOrEqual(abs(out.l[t]), peak * 1.01, "left \(t)") }
        // The first `size` frames after the jump are the plain stream delayed (the earlier input, not zeros).
        for t in 0..<2048 {
            XCTAssertEqual(out.l[t], inL(10000 + t - 2048), accuracy: 1e-4, "dry left \(t)")
            XCTAssertEqual(out.r[t], inR(10000 + t - 2048), accuracy: 1e-4, "dry right \(t)")
        }
        for t in (3 * 2048)..<out.l.count {
            XCTAssertEqual(out.l[t], 0.5 * inL(10000 + t - 2048), accuracy: 1e-3, "mixed left \(t)")
            XCTAssertEqual(out.r[t], 0.5 * inR(10000 + t - 2048), accuracy: 1e-3, "mixed right \(t)")
        }
    }

    func testMasksOnlyAffectTheirSlices() {
        let p = StemProcessor(size: size, hop: hop)
        let r = rows(10, 0, 0, 255)
        defer { p.deallocate(); r.deallocate() }
        let out = run(p, from: 0, to: 26000, songFrame: 0, levels: .noVoice, window: window(r, first: 10, count: 10))
        // Slices 10..19 end at song frames 5120..10240; far past that the sound is untouched.
        for t in 20000..<24000 {
            XCTAssertEqual(out.l[t], inL(t - 2048), accuracy: 1e-4, "left \(t)")
            XCTAssertEqual(out.r[t], inR(t - 2048), accuracy: 1e-4, "right \(t)")
        }
    }

    // A slider moves in the middle of a song: the sound goes from direct to one window late without a hole.
    func testTakingOverMidSongHasNoHole() {
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        XCTAssertFalse(p.filled)
        var l = (0..<10000).map { inL($0) }, r = (0..<10000).map { inR($0) }
        var t = 0
        while t < 10000 {
            let n = min(1000, 10000 - t)
            l.withUnsafeMutableBufferPointer { lp in
                r.withUnsafeMutableBufferPointer { rp in
                    p.feed(left: lp.baseAddress! + t, right: rp.baseAddress! + t, frames: n, songFrame: t)
                }
            }
            t += n
        }
        for t in 0..<10000 { XCTAssertEqual(l[t], inL(t)) }     // feeding leaves the sound alone
        XCTAssertTrue(p.filled)
        p.fadeFromDirect()
        let out = run(p, from: 10000, to: 20000, songFrame: 10000, levels: .flat, window: StemMaskWindow())
        for t in 0..<1024 {
            let direct = Float(1024 - t) / 1024
            let want = inL(10000 + t) * direct + inL(10000 + t - 2048) * (1 - direct)
            XCTAssertEqual(out.l[t], want, accuracy: 1e-3, "fade \(t)")
        }
        for t in 1024..<out.l.count {
            XCTAssertEqual(out.l[t], inL(10000 + t - 2048), accuracy: 1e-4, "left \(t)")
            XCTAssertEqual(out.r[t], inR(10000 + t - 2048), accuracy: 1e-4, "right \(t)")
        }
    }

    // After a blend: the masks follow the song's own time, and the blend part (before `firstAllowed`) is untouched.
    func testMaskOffsetAndFirstAllowed() {
        XCTAssertEqual(StemMaskWindow.firstSlice(notBefore: 0, size: 2048, hop: 512), 0)
        XCTAssertEqual(StemMaskWindow.firstSlice(notBefore: 1, size: 2048, hop: 512), 5)
        XCTAssertEqual(StemMaskWindow.firstSlice(notBefore: 5120, size: 2048, hop: 512), 14)
        XCTAssertEqual(MaskFile.nearestSlice(endingAt: 1279, hop: 512), 2)
        XCTAssertEqual(MaskFile.nearestSlice(endingAt: 1280, hop: 512), 3)
        XCTAssertEqual(MaskFile.nearestSlice(endingAt: -300, hop: 512), -1)

        let p = StemProcessor(size: size, hop: hop)
        let r = rows(400, 0, 0, 255)
        defer { p.deallocate(); r.deallocate() }
        var w = window(r, first: 0, count: 400)
        w.firstAllowed = StemMaskWindow.firstSlice(notBefore: 110_000, size: size, hop: hop)
        // The item starts at song frame 100 000 and the song plays alone from 110 000.
        var l = (0..<30000).map { inL($0) }, rr = (0..<30000).map { inR($0) }
        l.withUnsafeMutableBufferPointer { lp in
            rr.withUnsafeMutableBufferPointer { rp in
                p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 30000, songFrame: 0, maskOffset: 100_000,
                          levels: .noVoice, window: w)
            }
        }
        for t in 2048..<(10000 + 2048 - 512) { XCTAssertEqual(l[t], inL(t - 2048), accuracy: 1e-4, "blend \(t)") }
        for t in (10000 + 2 * 2048 + 1024)..<30000 { XCTAssertLessThan(abs(l[t]), 1e-3, "song \(t)") }
    }
}
