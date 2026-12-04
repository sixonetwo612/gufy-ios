import XCTest
@testable import GufyPlayer

// Finding where sound starts and stops in mono samples.
final class SilenceFinderTests: XCTestCase {
    // Zeros, then a 440 Hz tone (amplitude 0.5), then zeros.
    static func signal(zerosBefore: Int, tone: Int, zerosAfter: Int, rate: Double = 44100) -> [Float] {
        var out = [Float](repeating: 0, count: zerosBefore)
        for i in 0..<tone {
            out.append(Float(0.5 * sin(2.0 * Double.pi * 440.0 * Double(i) / rate)))
        }
        out += [Float](repeating: 0, count: zerosAfter)
        return out
    }

    func testToneInTheMiddle() {
        let s = Self.signal(zerosBefore: 44100, tone: 88200, zerosAfter: 66150)
        XCTAssertEqual(s.count, 198450)
        XCTAssertEqual(SilenceFinder.firstSound(s, rate: 44100), 44100)
        XCTAssertEqual(SilenceFinder.lastSound(s, rate: 44100), 132300)
    }

    func testAllZeros() {
        let s = [Float](repeating: 0, count: 44100)
        XCTAssertNil(SilenceFinder.firstSound(s, rate: 44100))
        XCTAssertNil(SilenceFinder.lastSound(s, rate: 44100))
    }

    func testEmpty() {
        XCTAssertNil(SilenceFinder.firstSound([], rate: 44100))
        XCTAssertNil(SilenceFinder.lastSound([], rate: 44100))
    }

    func testThresholdEdge() {
        let quiet = [Float](repeating: 0.0009, count: 4410)
        XCTAssertNil(SilenceFinder.firstSound(quiet, rate: 44100))
        XCTAssertNil(SilenceFinder.lastSound(quiet, rate: 44100))
        let soft = [Float](repeating: 0.0011, count: 4410)
        XCTAssertEqual(SilenceFinder.firstSound(soft, rate: 44100), 0)
        XCTAssertEqual(SilenceFinder.lastSound(soft, rate: 44100), 4410)
    }

    func testSingleLoudSample() {
        var s = [Float](repeating: 0, count: 44100)
        s[100] = 0.5
        XCTAssertEqual(SilenceFinder.firstSound(s, rate: 44100), 0)
    }
}
