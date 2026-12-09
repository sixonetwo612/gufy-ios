import XCTest
@testable import GufyPlayer

// Batch 8 (B5 contract): pins the rules of EvenGainRamp (Core/EvenVolume.swift).
final class EvenGainRampTests: XCTestCase {
    // Runs the ramp over `count` frames of `channels` channels filled with `value`, in calls of `chunk` frames.
    private func run(_ ramp: inout EvenGainRamp, channels: Int = 2, count: Int, value: Float = 1, chunk: Int = .max) -> [[Float]] {
        var data = (0..<channels).map { _ in [Float](repeating: value, count: count) }
        var start = 0
        while start < count {
            let n = min(chunk, count - start)
            let ptrs = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: channels)
            var bufs: [UnsafeMutablePointer<Float>] = []
            for c in 0..<channels {
                let b = UnsafeMutablePointer<Float>.allocate(capacity: n)
                for i in 0..<n { b[i] = data[c][start + i] }
                ptrs[c] = b; bufs.append(b)
            }
            ramp.apply(channels: UnsafePointer(ptrs), channelCount: channels, count: n)
            for c in 0..<channels { for i in 0..<n { data[c][start + i] = bufs[c][i] }; bufs[c].deallocate() }
            ptrs.deallocate()
            start += n
        }
        return data
    }

    func testLinearRampThenSteady() {
        var r = EvenGainRamp(from: 0, to: 1, frames: 4)
        let out = run(&r, count: 6)
        XCTAssertEqual(out[0], [0.25, 0.5, 0.75, 1, 1, 1])
        XCTAssertEqual(out[1], out[0])
        XCTAssertEqual(r.current, 1)
        XCTAssertTrue(r.isUnity)
    }

    func testRampCarriesOnAcrossCalls() {
        var a = EvenGainRamp(from: 0, to: 1, frames: 4)
        var b = EvenGainRamp(from: 0, to: 1, frames: 4)
        XCTAssertEqual(run(&a, count: 6, chunk: 1), run(&b, count: 6))
    }

    func testLastRampFrameIsExactlyTarget() {
        var r = EvenGainRamp(from: 1, to: 0.3, frames: 7)
        let out = run(&r, channels: 1, count: 12)[0]
        XCTAssertEqual(out[6], 0.3)
        for v in out[6...] { XCTAssertEqual(v, 0.3) }
        for v in out { XCTAssertGreaterThanOrEqual(v, 0.3); XCTAssertLessThanOrEqual(v, 1) }
    }

    func testZeroFramesJumps() {
        var r = EvenGainRamp(from: 1, to: 0.5, frames: 0)
        XCTAssertEqual(run(&r, channels: 1, count: 3)[0], [0.5, 0.5, 0.5])
    }

    func testSteady() {
        var r = EvenGainRamp(steady: 2)
        XCTAssertEqual(run(&r, channels: 1, count: 2, value: 0.25)[0], [0.5, 0.5])
    }

    func testUnityLeavesSamplesUntouched() {
        var r = EvenGainRamp(steady: 1)
        XCTAssertTrue(r.isUnity)
        XCTAssertEqual(run(&r, channels: 1, count: 3, value: 0.7)[0], [0.7, 0.7, 0.7])
    }

    func testRampFrames() {
        XCTAssertEqual(EvenGainRamp.rampFrames(sampleRate: 44100), 44100)
        XCTAssertEqual(EvenGainRamp.rampFrames(sampleRate: 48000), 48000)
        XCTAssertEqual(EvenGainRamp.rampFrames(sampleRate: 0), 0)
    }
}
