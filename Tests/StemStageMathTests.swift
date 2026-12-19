import XCTest
@testable import GufyPlayer

// Pins StageMath (the rules at the top of Sources/Core/StemStageMath.swift).
final class StemStageMathTests: XCTestCase {
    func testWrap() {
        XCTAssertEqual(StageMath.wrap(190), -170, accuracy: 1e-4)
        XCTAssertEqual(StageMath.wrap(-180), 180, accuracy: 1e-4)
        XCTAssertEqual(StageMath.wrap(540), 180, accuracy: 1e-4)
        XCTAssertEqual(StageMath.wrap(-190), 170, accuracy: 1e-4)
        XCTAssertEqual(StageMath.wrap(0), 0, accuracy: 1e-4)
    }

    func testTurningTheHeadMovesEveryStemTheOtherWay() {
        XCTAssertEqual(StageMath.relativeAngle(stem: 0, headYaw: 30), -30, accuracy: 1e-4)
        XCTAssertEqual(StageMath.relativeAngle(stem: -170, headYaw: 30), 160, accuracy: 1e-4)
        let input = StageLayout.around.input(headYaw: 30, sampleRate: 44_100)
        XCTAssertTrue(input.on)
        XCTAssertEqual(input.voice, -30, accuracy: 1e-4)
        XCTAssertEqual(input.drums, 150, accuracy: 1e-4)
        XCTAssertEqual(input.bass, -140, accuracy: 1e-4)
        XCTAssertEqual(input.other, 80, accuracy: 1e-4)
        XCTAssertFalse(StageInput.off.on)
    }

    func testWoodworthDelay() {
        XCTAssertEqual(StageMath.interauralDelay(angle: 90), 0.000656, accuracy: 1e-6)
        XCTAssertEqual(StageMath.interauralDelay(angle: -90), 0.000656, accuracy: 1e-6)
        XCTAssertEqual(StageMath.interauralDelay(angle: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(StageMath.interauralDelay(angle: 180), 0, accuracy: 1e-9)
        XCTAssertEqual(StageMath.interauralDelay(angle: 30), 0.000261, accuracy: 1e-6)
        XCTAssertEqual(StageMath.interauralDelay(angle: 150), 0.000261, accuracy: 1e-6)
    }

    func testTheFarEarIsLate() {
        let right = StageMath.earDelays(angle: 90)
        XCTAssertEqual(right.left, 0.000656, accuracy: 1e-6)
        XCTAssertEqual(right.right, 0, accuracy: 1e-9)
        let left = StageMath.earDelays(angle: -90)
        XCTAssertEqual(left.left, 0, accuracy: 1e-9)
        XCTAssertEqual(left.right, 0.000656, accuracy: 1e-6)
        let front = StageMath.earDelays(angle: 0)
        XCTAssertEqual(front.left, 0, accuracy: 1e-9)
        XCTAssertEqual(front.right, 0, accuracy: 1e-9)
    }

    func testEarGains() {
        func check(_ angle: Float, _ f: Double, _ l: Float, _ r: Float, line: UInt = #line) {
            let g = StageMath.earGains(angle: angle, frequency: f)
            XCTAssertEqual(g.left, l, accuracy: 0.001, "left at \(angle) deg \(f) Hz", line: line)
            XCTAssertEqual(g.right, r, accuracy: 0.001, "right at \(angle) deg \(f) Hz", line: line)
        }
        check(0, 10_000, 1, 1)
        check(0, 300, 1, 1)
        check(90, 0, 1, 1)
        check(90, 10_000, 0.402, 1)
        check(-90, 10_000, 1, 0.402)
        check(90, 1_000, 0.877, 1)
        check(180, 10_000, 0.569, 0.569)
    }

    func testNoEarIsEverLouderAndFrontAndBackAreMono() {
        for degrees in stride(from: -180, through: 180, by: 5) {
            for f in stride(from: 0.0, through: 22_000, by: 500) {
                let g = StageMath.earGains(angle: Float(degrees), frequency: f)
                XCTAssertLessThanOrEqual(g.left, 1)
                XCTAssertLessThanOrEqual(g.right, 1)
                XCTAssertGreaterThan(g.left, 0)
                XCTAssertGreaterThan(g.right, 0)
                if degrees == 0 || abs(degrees) == 180 {
                    XCTAssertEqual(g.left, g.right, accuracy: 1e-6)
                }
            }
        }
    }

    func testFillResponse() {
        let size = 2048, bins = size / 2 + 1
        var lr = [Float](repeating: 9, count: bins), li = lr, rr = lr, ri = lr
        lr.withUnsafeMutableBufferPointer { lr in li.withUnsafeMutableBufferPointer { li in
            rr.withUnsafeMutableBufferPointer { rr in ri.withUnsafeMutableBufferPointer { ri in
                StageMath.fillResponse(angle: 90, sampleRate: 48_000, size: size, leftRe: lr.baseAddress!,
                                       leftIm: li.baseAddress!, rightRe: rr.baseAddress!, rightIm: ri.baseAddress!)
            } }
        } }
        // Bin 0 and the top bin are real.
        XCTAssertEqual(li[0], 0); XCTAssertEqual(ri[0], 0)
        XCTAssertEqual(li[bins - 1], 0); XCTAssertEqual(ri[bins - 1], 0)
        XCTAssertEqual(lr[0], 1, accuracy: 1e-6)
        // The right ear (near) has no delay: real response.
        for k in 0..<bins { XCTAssertEqual(ri[k], 0, accuracy: 1e-6) }
        // The left ear at bin 100 (2343.75 Hz): gain times a phase of 2 pi f tau.
        let f = 100.0 * 48_000 / Double(size)
        let g = StageMath.earGains(angle: 90, frequency: f).left
        let phase = 2 * Double.pi * f * StageMath.interauralDelay(angle: 90)
        XCTAssertEqual(lr[100], g * Float(cos(phase)), accuracy: 1e-5)
        XCTAssertEqual(li[100], -g * Float(sin(phase)), accuracy: 1e-5)
        XCTAssertEqual((lr[100] * lr[100] + li[100] * li[100]).squareRoot(), g, accuracy: 1e-5)
    }

    func testPackUndoesUnpack() {
        let cases: [(Float, Float, Float, Float)] = [(1, 2, 3, 4), (-0.5, 0.25, 0.75, -1), (0, 0, 0, 0)]
        for (a, b, c, d) in cases {
            let u = StageMath.unpack(a: a, b: b, c: c, d: d)
            let p = StageMath.pack(lRe: u.lRe, lIm: u.lIm, rRe: u.rRe, rIm: u.rIm)
            XCTAssertEqual(p.re, a, accuracy: 1e-6)
            XCTAssertEqual(p.im, b, accuracy: 1e-6)
            XCTAssertEqual(p.mirrorRe, c, accuracy: 1e-6)
            XCTAssertEqual(p.mirrorIm, d, accuracy: 1e-6)
        }
    }

    func testUnpackSplitsTheChannels() {
        // Only the right channel (real part 0): X(k) = i R(k) with R(k) = (3, 4), R(size - k) = (3, -4).
        let u = StageMath.unpack(a: -4, b: 3, c: 4, d: 3)
        XCTAssertEqual(u.lRe, 0, accuracy: 1e-6)
        XCTAssertEqual(u.lIm, 0, accuracy: 1e-6)
        XCTAssertEqual(u.rRe, 3, accuracy: 1e-6)
        XCTAssertEqual(u.rIm, 4, accuracy: 1e-6)
        // Only the left channel: X(k) = (1, 2), X(size - k) = (1, -2).
        let v = StageMath.unpack(a: 1, b: 2, c: 1, d: -2)
        XCTAssertEqual(v.lRe, 1, accuracy: 1e-6)
        XCTAssertEqual(v.lIm, 2, accuracy: 1e-6)
        XCTAssertEqual(v.rRe, 0, accuracy: 1e-6)
        XCTAssertEqual(v.rIm, 0, accuracy: 1e-6)
    }

    func testYawSmoothingTakesTheShortWay() {
        XCTAssertEqual(StageMath.smoothYaw(current: 170, target: -170, dt: 0.08, tau: 0.08), -177.358, accuracy: 0.01)
        XCTAssertEqual(StageMath.smoothYaw(current: 10, target: 40, dt: 100), 40, accuracy: 0.001)
        XCTAssertEqual(StageMath.smoothYaw(current: 10, target: 40, dt: 0), 10, accuracy: 0.001)
    }
}
