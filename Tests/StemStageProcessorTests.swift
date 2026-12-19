import XCTest
@testable import GufyPlayer

// Pins the Stage path of StemProcessor (rules at the top of StemStageMath.swift).
final class StemStageProcessorTests: XCTestCase {
    private let size = 2048
    private let hop = 512
    private let bins = 1025

    private func noise(_ count: Int, seed: UInt32) -> [Float] {
        var x = seed
        return (0..<count).map { _ in
            x = x &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: x)) / Float(Int32.max) * 0.5
        }
    }

    // A window of `slices` slices, every bin the same (d, b, v) bytes. The caller frees it.
    private func rows(_ slices: Int, _ d: UInt8, _ b: UInt8, _ v: UInt8) -> UnsafeMutablePointer<UInt8> {
        let p = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        for i in 0..<(slices * bins) { p[i * 3] = d; p[i * 3 + 1] = b; p[i * 3 + 2] = v }
        return p
    }

    private func window(_ p: UnsafeMutablePointer<UInt8>, count: Int) -> StemMaskWindow {
        var w = StemMaskWindow()
        w.bins = bins
        w.current = StemMaskSpan(rows: UnsafePointer(p), firstSlice: 0, sliceCount: count)
        return w
    }

    // Runs the whole input through in chunks. `stage == nil` calls without the argument at all.
    private func run(_ p: StemProcessor, _ l0: [Float], _ r0: [Float], window w: StemMaskWindow,
                     stage: ((Int) -> StageInput)?) -> (l: [Float], r: [Float]) {
        var l = l0, r = r0
        let chunk = 1000
        var t = 0
        while t < l.count {
            let n = min(chunk, l.count - t)
            let at = t
            l.withUnsafeMutableBufferPointer { lp in
                r.withUnsafeMutableBufferPointer { rp in
                    if let stage {
                        p.process(left: lp.baseAddress! + at, right: rp.baseAddress! + at, frames: n, songFrame: at,
                                  levels: .flat, window: w, stage: stage(at))
                    } else {
                        p.process(left: lp.baseAddress! + at, right: rp.baseAddress! + at, frames: n, songFrame: at,
                                  levels: .flat, window: w)
                    }
                }
            }
            t += n
        }
        return (l, r)
    }

    private func rms(_ x: [Float], from: Int) -> Float {
        var s: Float = 0
        for i in from..<x.count { s += x[i] * x[i] }
        return (s / Float(x.count - from)).squareRoot()
    }

    private func stage(_ voice: Float, _ drums: Float = 0, _ bass: Float = 0, _ other: Float = 0) -> StageInput {
        StageInput(on: true, sampleRate: 48_000, voice: voice, drums: drums, bass: bass, other: other)
    }

    func testStageOffIsBitIdentical() {
        let n = 20_000
        let l = noise(n, seed: 1), r = noise(n, seed: 2)
        let m = rows(60, 30, 40, 100)
        defer { m.deallocate() }
        let a = StemProcessor(size: size, hop: hop), b = StemProcessor(size: size, hop: hop)
        defer { a.deallocate(); b.deallocate() }
        let w = window(m, count: 60)
        let withOff = run(a, l, r, window: w, stage: { _ in .off })
        let without = run(b, l, r, window: w, stage: nil)
        XCTAssertEqual(withOff.l.map(\.bitPattern), without.l.map(\.bitPattern))
        XCTAssertEqual(withOff.r.map(\.bitPattern), without.r.map(\.bitPattern))
    }

    func testAllAnglesZeroGivesIdenticalEars() {
        let n = 20_000
        let l = noise(n, seed: 3), r = noise(n, seed: 4)
        let m = rows(60, 0, 0, 255)
        defer { m.deallocate() }
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        let out = run(p, l, r, window: window(m, count: 60), stage: { _ in self.stage(0) })
        for t in (2 * size)..<n {
            XCTAssertEqual(out.l[t], out.r[t], accuracy: 1e-5, "frame \(t)")
        }
        XCTAssertGreaterThan(rms(out.l, from: 2 * size), 0.01)
    }

    func testVoiceAtNinetyIsLouderOnTheRight() {
        let n = 30_000
        let l = noise(n, seed: 5), r = noise(n, seed: 6)
        let m = rows(80, 0, 0, 255)
        defer { m.deallocate() }
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        let out = run(p, l, r, window: window(m, count: 80), stage: { _ in self.stage(90) })
        XCTAssertGreaterThan(rms(out.r, from: 2 * size), rms(out.l, from: 2 * size))
    }

    func testNoMaskRowsPlaysUnchangedWithStageOn() {
        let n = 20_000
        let l = noise(n, seed: 7), r = noise(n, seed: 8)
        let a = StemProcessor(size: size, hop: hop), b = StemProcessor(size: size, hop: hop)
        defer { a.deallocate(); b.deallocate() }
        let on = run(a, l, r, window: StemMaskWindow(), stage: { _ in self.stage(90, 180, -110, 110) })
        let off = run(b, l, r, window: StemMaskWindow(), stage: nil)
        XCTAssertEqual(on.l.map(\.bitPattern), off.l.map(\.bitPattern))
        XCTAssertEqual(on.r.map(\.bitPattern), off.r.map(\.bitPattern))
    }

    // 10 s of stereo noise at 48 kHz; the head turns 1 degree every 1600 frames so the tables refill.
    func testBenchmarkStageVersusOff() {
        let n = 480_000
        let l = noise(n, seed: 9), r = noise(n, seed: 10)
        let slices = n / hop + 4
        let m = rows(slices, 20, 30, 150)
        defer { m.deallocate() }
        let w = window(m, count: slices)
        func time(_ stageFor: ((Int) -> StageInput)?) -> Double {
            let p = StemProcessor(size: size, hop: hop)
            defer { p.deallocate() }
            let start = CFAbsoluteTimeGetCurrent()
            _ = run(p, l, r, window: w, stage: stageFor)
            return CFAbsoluteTimeGetCurrent() - start
        }
        let off = time(nil)
        let on = time { t in
            let yaw = Float(t / 1600)
            return StageLayout.around.input(headYaw: yaw, sampleRate: 48_000)
        }
        let still = time { _ in StageLayout.around.input(headYaw: 0, sampleRate: 48_000) }
        print("STAGE BENCH off=\(off) s, on=\(on) s, on-with-still-head=\(still) s")
        XCTAssertLessThan(on, 2.0 * off + 0.05)
    }
}
