import XCTest
@testable import GufyPlayer

// Pins the rules in Sources/Core/HeadGesture.swift (nod to like, shake to skip).
final class HeadGestureTests: XCTestCase {
    private typealias Key = HeadGestureScript.Key

    private func run(_ samples: [HeadSample], spec: HeadGestureSpec = HeadGestureSpec()) -> [HeadGesture] {
        var d = HeadGestureDetector(spec: spec)
        return samples.compactMap { d.feed($0) }
    }

    /// Pitch-only triangle wave between -amp and +amp, one corner every `step` seconds, then still for 1.5 s.
    private func triangle(pitch: Bool, amp: Double, step: Double, corners: Int) -> [HeadSample] {
        var keys = [Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0)]
        for i in 0..<corners {
            let v = i % 2 == 0 ? -amp : amp
            keys.append(Key(time: 0.8 + Double(i + 1) * step, pitch: pitch ? v : 0, yaw: pitch ? 0 : v))
        }
        let end = keys.last!.time
        keys.append(Key(time: end + step, pitch: 0, yaw: 0))
        keys.append(Key(time: end + step + 1.5, pitch: 0, yaw: 0))
        return HeadGestureScript.samples(keys)
    }

    // MARK: script helper

    func testScriptInterpolatesStraightLines() {
        let s = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.1, pitch: -10, yaw: 4)], rate: 20)
        XCTAssertEqual(s.count, 3)
        assertClose(s.map(\.time), [0, 0.05, 0.1])
        assertClose(s.map(\.pitch), [0, -5, -10])
        assertClose(s.map(\.yaw), [0, 2, 4])
        XCTAssertTrue(HeadGestureScript.samples([]).isEmpty)
    }

    // MARK: gestures that fire

    func testNodIsDetected() {
        XCTAssertEqual(run(HeadGestureScript.nod()), [.nod])
    }

    func testShakeIsDetected() {
        XCTAssertEqual(run(HeadGestureScript.shake()), [.shake])
    }

    func testNodWithSlightYawDriftStillCounts() {
        let s = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                           Key(time: 1.1, pitch: -18, yaw: 4), Key(time: 1.4, pitch: 0, yaw: 0),
                                           Key(time: 2.4, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(s), [.nod])
    }

    func testShakeAcrossTheYawWrapStillCounts() {
        let s = HeadGestureScript.shake().map { sample -> HeadSample in
            var y = sample.yaw + 175
            if y > 180 { y -= 360 }
            return HeadSample(time: sample.time, pitch: sample.pitch, yaw: y)
        }
        XCTAssertEqual(run(s), [.shake])
    }

    func testDoubleNodCounts() {
        let s = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                           Key(time: 1.05, pitch: -16, yaw: 0), Key(time: 1.3, pitch: 0, yaw: 0),
                                           Key(time: 1.55, pitch: -16, yaw: 0), Key(time: 1.8, pitch: 0, yaw: 0),
                                           Key(time: 3.0, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(s), [.nod])
    }

    // MARK: movements that must not fire

    func testSmallNodIsIgnored() {
        XCTAssertEqual(run(HeadGestureScript.nod(depth: 6)), [])
    }

    func testNodThatStartsUpIsIgnored() {
        XCTAssertEqual(run(HeadGestureScript.nod(depth: -18)), [])
    }

    func testLookingDownAtThePhoneIsIgnored() {
        let slow = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                              Key(time: 1.8, pitch: -30, yaw: 0), Key(time: 3.8, pitch: -30, yaw: 0),
                                              Key(time: 4.8, pitch: 0, yaw: 0), Key(time: 6, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(slow), [])
        let quick = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                               Key(time: 1.2, pitch: -30, yaw: 0), Key(time: 3.2, pitch: -30, yaw: 0),
                                               Key(time: 3.6, pitch: 0, yaw: 0), Key(time: 5, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(quick), [])
    }

    func testLookingLeftAndBackIsIgnored() {
        let s = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                           Key(time: 1.1, pitch: 0, yaw: -40), Key(time: 1.4, pitch: 0, yaw: 0),
                                           Key(time: 2.6, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(s), [])
    }

    func testBobbingToTheBeatNeverFires() {
        // 14-degree swings every 0.25 s for 6 s: each swing is nod-sized, but it never stops.
        XCTAssertEqual(run(triangle(pitch: true, amp: 7, step: 0.25, corners: 24)), [])
    }

    func testLongHeadShakingToMusicNeverFires() {
        XCTAssertEqual(run(triangle(pitch: false, amp: 15, step: 0.25, corners: 12)), [])
    }

    func testDiagonalMoveIsIgnored() {
        let s = HeadGestureScript.samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                                           Key(time: 1.1, pitch: -18, yaw: -14), Key(time: 1.4, pitch: 0, yaw: 0),
                                           Key(time: 2.4, pitch: 0, yaw: 0)])
        XCTAssertEqual(run(s), [])
    }

    func testJitterIsIgnored() {
        var s: [HeadSample] = []
        for i in 0..<250 {
            let pitch: Double = i % 2 == 0 ? 1.5 : -1.5
            let yaw: Double = i % 3 == 0 ? 1.5 : -1.0
            s.append(HeadSample(time: Double(i) / 25.0, pitch: pitch, yaw: yaw))
        }
        XCTAssertEqual(run(s), [])
    }

    // MARK: cooldown and input hygiene

    func testCooldownSwallowsTheNextNod() {
        let three = HeadGestureScript.nod() + HeadGestureScript.nod(start: 2.4) + HeadGestureScript.nod(start: 7.2)
        XCTAssertEqual(run(three), [.nod, .nod, .nod])
        var spec = HeadGestureSpec()
        spec.cooldown = 5
        XCTAssertEqual(run(three, spec: spec), [.nod, .nod])
    }

    func testSamplesThatGoBackInTimeAreIgnored() {
        let nod = HeadGestureScript.nod()
        XCTAssertEqual(run(nod + nod), [.nod])
    }

    func testResetForgetsAHalfDoneNod() {
        var d = HeadGestureDetector()
        let nod = HeadGestureScript.nod()
        let half = nod.filter { $0.time <= 1.1 }
        XCTAssertTrue(half.compactMap { d.feed($0) }.isEmpty)
        d.reset()
        let rest = nod.filter { $0.time > 1.1 }
        XCTAssertTrue(rest.compactMap { d.feed($0) }.isEmpty)
    }
}

private func assertClose(_ a: [Double], _ b: [Double], accuracy: Double = 1e-9, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}
