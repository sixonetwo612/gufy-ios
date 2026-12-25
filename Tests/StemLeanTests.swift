import XCTest
@testable import GufyPlayer

// Pins lean in to solo (the rules at the top of Sources/Core/StemLean.swift).
final class StemLeanTests: XCTestCase {
    private func targets(_ layout: StageLayout, yaw: Float, levels: StemLevels = .flat, lean: Bool = true) -> LeanGains {
        LeanMath.targets(stage: layout.input(headYaw: yaw, sampleRate: 48_000, lean: lean), levels: levels)
    }

    private func check(_ g: LeanGains, _ v: Float, _ d: Float, _ b: Float, _ o: Float, line: UInt = #line) {
        XCTAssertEqual(g.voice, v, accuracy: 0.001, "voice", line: line)
        XCTAssertEqual(g.drums, d, accuracy: 0.001, "drums", line: line)
        XCTAssertEqual(g.bass, b, accuracy: 0.001, "bass", line: line)
        XCTAssertEqual(g.other, o, accuracy: 0.001, "other", line: line)
    }

    // MARK: the gain math

    func testFocusCone() {
        XCTAssertEqual(LeanMath.focus(angle: 0), 1)
        XCTAssertEqual(LeanMath.focus(angle: 20), 1, accuracy: 1e-5)
        XCTAssertEqual(LeanMath.focus(angle: -35), 0.5, accuracy: 1e-5)
        XCTAssertEqual(LeanMath.focus(angle: 50), 0, accuracy: 1e-5)
        XCTAssertEqual(LeanMath.focus(angle: 180), 0)
        XCTAssertEqual(LeanMath.focus(angle: 350), 1, "10 degrees the other way round")
    }

    func testFacingForwardKeepsTheWholeBand() {
        check(targets(.around, yaw: 0), 1.1885, 1, 1, 1)
        check(targets(.wide, yaw: 0), 1.1885, 1, 1, 1)
        check(targets(.around, yaw: -55), 1, 1, 1, 1)
    }

    func testFacingAStemSolosIt() {
        check(targets(.around, yaw: -75), 0.6774, 0.6774, 1.2063, 0.6774)
        check(targets(.around, yaw: -110), 0.3548, 0.3548, 1.4125, 0.3548)
        check(targets(.around, yaw: 110), 0.3548, 0.3548, 0.3548, 1.4125)
        check(targets(.around, yaw: 180), 0.3548, 1.4125, 0.3548, 0.3548)
        check(targets(.wide, yaw: -60), 0.3548, 0.3548, 1.4125, 0.3548)
    }

    func testBetweenTwoStemsBothStayUp() {
        check(targets(.around, yaw: -145), 0.6774, 1.0117, 1.0117, 0.6774)
    }

    func testLeanOffIsExactlyOne() {
        for yaw in stride(from: Float(-180), through: 180, by: 15) {
            XCTAssertEqual(targets(.around, yaw: yaw, lean: false), .one)
        }
    }

    func testLookingAtAMutedStemPullsNobodyDown() {
        let g = targets(.around, yaw: -110, levels: StemLevels(voice: 1, drums: 1, bass: 0, other: 1))
        XCTAssertEqual(g.voice, 1)
        XCTAssertEqual(g.drums, 1)
        XCTAssertEqual(g.other, 1)
        // Half up pulls half as hard.
        check(targets(.around, yaw: -110, levels: StemLevels(voice: 1, drums: 1, bass: 0.5, other: 1)),
              0.6774, 0.6774, 1.4125, 0.6774)
    }

    // Every head angle in both layouts: in range, the part looked at most is not softer, parts out of view are
    // never louder, and one degree of head turn never moves a gain by more than 0.07.
    func testRulesHoldAtEveryAngle() {
        for layout in [StageLayout.around, .wide] {
            var last: [Float]?
            for yaw in stride(from: Float(-180), through: 180, by: 1) {
                let stage = layout.input(headYaw: yaw, sampleRate: 48_000, lean: true)
                let t = LeanMath.targets(stage: stage, levels: .flat)
                let gains = [t.voice, t.drums, t.bass, t.other]
                let focus = [stage.voice, stage.drums, stage.bass, stage.other].map(LeanMath.focus(angle:))
                for i in 0..<4 {
                    XCTAssertGreaterThanOrEqual(gains[i], LeanMath.duck - 1e-4)
                    XCTAssertLessThanOrEqual(gains[i], LeanMath.lift + 1e-4)
                    if focus[i] == 0 { XCTAssertLessThanOrEqual(gains[i], 1, "stem \(i) at head \(yaw)") }
                }
                let most = focus.max()!
                if most > 0 {
                    XCTAssertGreaterThanOrEqual(gains[focus.firstIndex(of: most)!], 0.99, "head \(yaw)")
                }
                if let last {
                    for i in 0..<4 { XCTAssertEqual(gains[i], last[i], accuracy: 0.07, "stem \(i) at head \(yaw)") }
                }
                last = gains
            }
        }
    }

    func testSmoothGlidesAndLands() {
        let two = LeanGains(voice: 2, drums: 2, bass: 2, other: 2)
        XCTAssertEqual(LeanMath.smooth(current: .one, target: two, dt: 0.25, tau: 0.25).bass, 1.63212, accuracy: 1e-4)
        XCTAssertEqual(LeanMath.smooth(current: .one, target: two, dt: 0), .one)
        XCTAssertEqual(LeanMath.smooth(current: .one, target: two, dt: 100), two)
        // Back to normal ends at exactly 1, so the sound is bit-exact again.
        var g = two
        for _ in 0..<400 { g = LeanMath.smooth(current: g, target: .one, dt: 512.0 / 48_000) }
        XCTAssertEqual(g, .one)
    }

    // MARK: in the stem processor

    private let size = 2048, hop = 512, bins = 1025

    // Runs `input` (the same on both ears) through a fresh processor with every bin's mask = (drums, bass, voice).
    private func run(_ input: [Float], mask: (UInt8, UInt8, UInt8),
                     stage: (Int) -> StageInput) -> (l: [Float], r: [Float], leaning: Bool) {
        let slices = input.count / hop + 4
        let rows = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        defer { rows.deallocate() }
        for i in 0..<(slices * bins) { rows[i * 3] = mask.0; rows[i * 3 + 1] = mask.1; rows[i * 3 + 2] = mask.2 }
        var window = StemMaskWindow()
        window.bins = bins
        window.current = StemMaskSpan(rows: UnsafePointer(rows), firstSlice: 0, sliceCount: slices)
        let p = StemProcessor(size: size, hop: hop)
        defer { p.deallocate() }
        var l = input, r = input
        var t = 0
        while t < l.count {
            let n = min(1000, l.count - t)
            let at = t
            l.withUnsafeMutableBufferPointer { lp in
                r.withUnsafeMutableBufferPointer { rp in
                    p.process(left: lp.baseAddress! + at, right: rp.baseAddress! + at, frames: n, songFrame: at,
                              levels: .flat, window: window, stage: stage(at))
                }
            }
            t += n
        }
        return (l, r, p.leaning)
    }

    private func noise(_ count: Int, amplitude: Float) -> [Float] {
        var x: UInt32 = 7
        return (0..<count).map { _ in
            x = x &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: x)) / Float(Int32.max) * amplitude
        }
    }

    // Looking straight at the bass, everything else behind you.
    private func atBass(lean: Bool) -> StageInput {
        StageInput(on: true, lean: lean, sampleRate: 48_000, voice: 180, drums: 180, bass: 0, other: 180)
    }

    func testTheStemYouFaceGetsLouderAndTheRestSofter() {
        let n = 144_000     // 3 s: 12 time constants
        let input = noise(n, amplitude: 0.3)
        let masks: [((UInt8, UInt8, UInt8), Float)] = [((0, 255, 0), LeanMath.lift), ((255, 0, 0), LeanMath.duck),
                                                       ((0, 0, 255), LeanMath.duck), ((0, 0, 0), LeanMath.duck)]
        for (mask, gain) in masks {
            let plain = run(input, mask: mask) { _ in self.atBass(lean: false) }
            let leaned = run(input, mask: mask) { _ in self.atBass(lean: true) }
            XCTAssertFalse(plain.leaning)
            XCTAssertTrue(leaned.leaning)
            for t in stride(from: n - 4000, to: n, by: 7) {
                XCTAssertEqual(leaned.l[t], plain.l[t] * gain, accuracy: 0.001)
                XCTAssertEqual(leaned.r[t], plain.r[t] * gain, accuracy: 0.001)
            }
        }
    }

    // A steady tone while lean switches on and off again: never a jump between two samples bigger than the
    // loudest steady tone makes, and afterwards the gains are exactly normal.
    func testSwitchingMakesNoClick() {
        let n = 240_000
        let w = 2 * Double.pi * 200 / 48_000
        let input = (0..<n).map { Float(0.4 * sin(w * Double($0))) }
        let out = run(input, mask: (0, 255, 0)) { self.atBass(lean: $0 >= 24_000 && $0 < 96_000) }
        let most = Float(0.4 * w) * LeanMath.lift * 1.02
        var worst: Float = 0
        for t in (2 * size + 1)..<n { worst = max(worst, abs(out.l[t] - out.l[t - 1])) }
        XCTAssertLessThan(worst, most)
        XCTAssertFalse(out.leaning)
    }

    // A full-scale song with a lifted part goes over 1 here, and the tap's peak limiter brings it back under.
    func testLimiterKeepsALiftedStemUnderFullScale() {
        let n = 96_000
        let out = run(noise(n, amplitude: 1), mask: (0, 255, 0)) { _ in self.atBass(lean: true) }
        XCTAssertGreaterThan(out.l.map(abs).max()!, 1, "the lift alone would clip")
        var l = out.l, r = out.r
        var gain: Float = 1
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in
                var channels = [lp.baseAddress!, rp.baseAddress!]
                channels.withUnsafeMutableBufferPointer { c in
                    EQMath.limit(channels: UnsafePointer(c.baseAddress!), channelCount: 2, count: n,
                                 gain: &gain, release: EQMath.limiterRelease(sampleRate: 48_000))
                }
            }
        }
        XCTAssertLessThanOrEqual(l.map(abs).max()!, 1)
        XCTAssertLessThanOrEqual(r.map(abs).max()!, 1)
    }
}
