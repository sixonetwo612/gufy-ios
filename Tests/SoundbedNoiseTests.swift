import XCTest
@testable import GufyPlayer

// Batch 9b (B4): the soundbed noise stays in range, has a sensible loudness, no drift, and is repeatable.
final class SoundbedNoiseTests: XCTestCase {
    private let kinds: [SoundbedKind] = [.noise, .rain]
    private let rates: [Double] = [44_100, 48_000]
    private let seeds: [UInt64] = [0, 1, 42, 987_654_321]

    private func samples(_ kind: SoundbedKind, _ seed: UInt64, _ rate: Double, seconds: Int) -> [Float] {
        var noise = SoundbedNoise(kind: kind, seed: seed, sampleRate: rate)
        let total = Int(rate) * seconds
        var out = [Float](repeating: 0, count: total)
        // Fill in uneven blocks, like a real audio callback.
        out.withUnsafeMutableBufferPointer { buf in
            var done = 0
            while done < total {
                let n = min(471, total - done)
                noise.fill(buf.baseAddress! + done, count: n)
                done += n
            }
        }
        return out
    }

    func testRangeRmsAndMean() {
        for kind in kinds { for rate in rates { for seed in seeds {
            let s = samples(kind, seed, rate, seconds: 10)
            let tag = "\(kind) \(rate) \(seed)"
            XCTAssertTrue(s.allSatisfy { $0 >= -1 && $0 <= 1 }, tag)
            let mean = s.reduce(0.0) { $0 + Double($1) } / Double(s.count)
            XCTAssertEqual(mean, 0, accuracy: 0.02, tag)
            let n = Int(rate)
            for sec in 0..<10 {
                let part = s[(sec * n)..<((sec + 1) * n)]
                let rms = (part.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(n)).squareRoot()
                XCTAssertTrue(rms > 0.05 && rms < 0.3, "\(tag) second \(sec) rms \(rms)")
            }
        } } }
    }

    func testSameSeedSameSamplesDifferentSeedDiffers() {
        for kind in kinds {
            let a = samples(kind, 7, 44_100, seconds: 1)
            XCTAssertEqual(a, samples(kind, 7, 44_100, seconds: 1), "\(kind)")
            XCTAssertNotEqual(a, samples(kind, 8, 44_100, seconds: 1), "\(kind)")
        }
    }

    func testBlockSizeDoesNotChangeTheSound() {
        for kind in kinds {
            var one = SoundbedNoise(kind: kind, seed: 3, sampleRate: 48_000)
            var two = SoundbedNoise(kind: kind, seed: 3, sampleRate: 48_000)
            var a = [Float](repeating: 0, count: 1000)
            var b = [Float](repeating: 0, count: 1000)
            a.withUnsafeMutableBufferPointer { one.fill($0.baseAddress!, count: 1000) }
            b.withUnsafeMutableBufferPointer { p in
                two.fill(p.baseAddress!, count: 333)
                two.fill(p.baseAddress! + 333, count: 667)
            }
            XCTAssertEqual(a, b, "\(kind)")
        }
    }
}
