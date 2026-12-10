import XCTest
@testable import GufyPlayer

// Batch 9e, L1: pins TakeMath. Skipped until L1 builds it (remove the skip line in setUpWithError).
final class TakeMathTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9e L1: TakeMath not built yet")
    }

    func testLatency() {
        XCTAssertEqual(TakeMath.latencySeconds(input: 0.005, output: 0.01, ioBuffer: 0.0116), 0.0266, accuracy: 1e-12)
        XCTAssertEqual(TakeMath.latencySeconds(input: -1, output: .nan, ioBuffer: 0.01), 0.01, accuracy: 1e-12)
        XCTAssertEqual(TakeMath.latencySeconds(input: 0.4, output: 0.4, ioBuffer: 0), 0.5, accuracy: 1e-12)
        XCTAssertEqual(TakeMath.latencySeconds(input: .infinity, output: 0, ioBuffer: 0), 0, accuracy: 1e-12)
    }

    func testOffsetFrames() {
        XCTAssertEqual(TakeMath.offsetFrames(seconds: 0.0266, rate: 48000), 1277)
        XCTAssertEqual(TakeMath.offsetFrames(seconds: 0.01, rate: 44100), 441)
        XCTAssertEqual(TakeMath.offsetFrames(seconds: -0.1, rate: 48000), 0)
        XCTAssertEqual(TakeMath.offsetFrames(seconds: .nan, rate: 48000), 0)
        XCTAssertEqual(TakeMath.offsetFrames(seconds: 0.1, rate: .infinity), 0)
    }

    func testMixSample() {
        XCTAssertEqual(TakeMath.mix(song: 0.5, voice: 0.2, songGain: 1, voiceGain: 1), 0.7, accuracy: 1e-6)
        XCTAssertEqual(TakeMath.mix(song: 0.5, voice: 0.5, songGain: 0.8, voiceGain: 0), 0.4, accuracy: 1e-6)
        XCTAssertEqual(TakeMath.mix(song: 1, voice: 1, songGain: 1, voiceGain: 1), 1.0, accuracy: 1e-6)
        XCTAssertEqual(TakeMath.mix(song: -1, voice: -1, songGain: 1, voiceGain: 1), -1.0, accuracy: 1e-6)
        let knee = TakeMath.mix(song: 0.95, voice: 0, songGain: 1, voiceGain: 1)
        XCTAssertEqual(knee, Float(0.9 + 0.1 * tanh(0.5)), accuracy: 1e-6)
        XCTAssertLessThan(knee, 0.95)
    }

    func testMixArraysAndPeak() {
        let out = TakeMath.mix(song: [0.5, 0.5], voice: [0.1], songGain: 1, voiceGain: 1)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0], 0.6, accuracy: 1e-6)
        XCTAssertEqual(out[1], 0.5, accuracy: 1e-6)
        XCTAssertEqual(TakeMath.mix(song: [], voice: [0.2, 0.3], songGain: 1, voiceGain: 1).count, 2)
        XCTAssertEqual(TakeMath.mix(song: [], voice: [], songGain: 1, voiceGain: 1), [])
        XCTAssertEqual(TakeMath.peak([0.1, -0.7, 0.3]), 0.7, accuracy: 1e-6)
        XCTAssertEqual(TakeMath.peak([]), 0)
    }
}
