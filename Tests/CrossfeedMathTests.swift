import XCTest
@testable import GufyPlayer

// Batch 9b: pins CrossfeedMath / CrossfeedState (the rules at the top of CrossfeedMath.swift).
final class CrossfeedMathTests: XCTestCase {
    private func noise(_ count: Int, seed: UInt32) -> [Float] {
        var x = seed
        return (0..<count).map { _ in
            x = x &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: x)) / Float(Int32.max) * 0.8
        }
    }

    private func run(_ state: inout CrossfeedState, _ left: inout [Float], _ right: inout [Float], target: Float) {
        let count = left.count
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                state.process(left: l.baseAddress!, right: r.baseAddress!, count: count, target: target)
            }
        }
    }

    func testOffLeavesSamplesBitForBit() {
        var state = CrossfeedState()
        state.reset(sampleRate: 44_100, amount: 0)
        let l0 = noise(4096, seed: 1), r0 = noise(4096, seed: 2)
        var l = l0, r = r0
        run(&state, &l, &r, target: 0)
        XCTAssertEqual(l.map(\.bitPattern), l0.map(\.bitPattern))
        XCTAssertEqual(r.map(\.bitPattern), r0.map(\.bitPattern))
        XCTAssertEqual(state.lowLeft, 0)
        XCTAssertEqual(state.lowRight, 0)
    }

    func testHardLeftBleedsIntoRight() {
        var state = CrossfeedState()
        state.reset(sampleRate: 44_100, amount: 0.3)
        var l = [Float](repeating: 0.5, count: 4410), r = [Float](repeating: 0, count: 4410)
        run(&state, &l, &r, target: 0.3)
        XCTAssertEqual(r.last!, 0.3 * 0.5 / 1.3, accuracy: 0.001)
        XCTAssertEqual(l.last!, 0.5 / 1.3, accuracy: 0.001)
        XCTAssertGreaterThan(r[1], 0)
    }

    func testAmountGlidesNeverJumps() {
        var state = CrossfeedState()
        state.reset(sampleRate: 48_000, amount: 0)
        var before = state.amount
        for _ in 0..<CrossfeedMath.glideFrames {
            var l: [Float] = [0.1], r: [Float] = [-0.1]
            run(&state, &l, &r, target: 0.45)
            XCTAssertLessThanOrEqual(abs(state.amount - before), CrossfeedMath.stepPerFrame * 1.0001)
            before = state.amount
        }
        XCTAssertEqual(state.amount, 0.45)
        // And back down to off, then bit-exact pass-through again.
        var l = noise(CrossfeedMath.glideFrames, seed: 3), r = noise(CrossfeedMath.glideFrames, seed: 4)
        run(&state, &l, &r, target: 0)
        XCTAssertEqual(state.amount, 0)
        let l0 = noise(512, seed: 5), r0 = noise(512, seed: 6)
        var l2 = l0, r2 = r0
        run(&state, &l2, &r2, target: 0)
        XCTAssertEqual(l2.map(\.bitPattern), l0.map(\.bitPattern))
        XCTAssertEqual(r2.map(\.bitPattern), r0.map(\.bitPattern))
    }

    func testOutputClamped() {
        var state = CrossfeedState()
        state.reset(sampleRate: 44_100, amount: 0.5)
        var l = [Float](repeating: 2, count: 2048), r = [Float](repeating: -3, count: 2048)
        l[100] = .greatestFiniteMagnitude / 4
        run(&state, &l, &r, target: 0.5)
        XCTAssertTrue((l + r).allSatisfy { $0 >= -1 && $0 <= 1 })
    }

    func testWantedAmount() {
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: false, strength: 0.3, headphonesOnly: false, onHeadphones: true), 0)
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: true, strength: 0.3, headphonesOnly: true, onHeadphones: false), 0)
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: true, strength: 0.3, headphonesOnly: true, onHeadphones: true), Float(0.3))
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: true, strength: 0.45, headphonesOnly: false, onHeadphones: false), Float(0.45))
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: true, strength: 0.9, headphonesOnly: false, onHeadphones: true), 0.5)
        XCTAssertEqual(CrossfeedMath.wantedAmount(on: true, strength: -1, headphonesOnly: false, onHeadphones: true), 0)
    }

    func testSmoothing() {
        XCTAssertEqual(CrossfeedMath.smoothing(sampleRate: 44_100), 0.09491, accuracy: 0.0001)
        XCTAssertEqual(CrossfeedMath.smoothing(sampleRate: 0), CrossfeedMath.smoothing(sampleRate: 8000))
        XCTAssertTrue(CrossfeedMath.strengths.contains(Batch9Keys.crossfeedStrengthDefault))
    }
}
