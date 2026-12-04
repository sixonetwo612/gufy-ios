import XCTest
@testable import GufyPlayer

final class ToneMakerTests: XCTestCase {
    private func text(_ data: Data, _ start: Int, _ length: Int) -> String {
        return String(decoding: data.subdata(in: start..<(start + length)), as: UTF8.self)
    }

    private func uint32(_ data: Data, _ at: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(data[at + i]) << UInt32(8 * i) }
        return v
    }

    private func uint16(_ data: Data, _ at: Int) -> UInt16 {
        return UInt16(data[at]) | (UInt16(data[at + 1]) << 8)
    }

    func testHeaderFields() {
        let wav = ToneMaker.wavData(frequency: 220, seconds: 1)
        XCTAssertEqual(text(wav, 0, 4), "RIFF")
        XCTAssertEqual(text(wav, 8, 4), "WAVE")
        XCTAssertEqual(text(wav, 12, 4), "fmt ")
        XCTAssertEqual(uint16(wav, 20), 1)        // PCM
        XCTAssertEqual(uint16(wav, 22), 1)        // mono
        XCTAssertEqual(uint32(wav, 24), 44100)    // sample rate
        XCTAssertEqual(uint16(wav, 34), 16)       // bits per sample
        XCTAssertEqual(text(wav, 36, 4), "data")
    }

    func testDataSize() {
        let wav = ToneMaker.wavData(frequency: 220, seconds: 2)
        let expected = 2 * 44100 * 2
        XCTAssertEqual(Int(uint32(wav, 40)), expected)
        XCTAssertEqual(wav.count, 44 + expected)
        XCTAssertEqual(Int(uint32(wav, 4)), 36 + expected)
    }

    func testFirstAndLastSamplesNearZero() {
        let wav = ToneMaker.wavData(frequency: 220, seconds: 1)
        let first = Int16(bitPattern: uint16(wav, 44))
        XCTAssertLessThan(abs(Int(first)), 100)
        let last = Int16(bitPattern: uint16(wav, wav.count - 2))
        XCTAssertLessThan(abs(Int(last)), 100)
    }

    // Sample number `i` of a 16-bit mono WAV made by ToneMaker (the header is 44 bytes).
    private func sample(_ wav: Data, _ i: Int) -> Int {
        return Int(Int16(bitPattern: uint16(wav, 44 + 2 * i)))
    }

    func testQuietEdgesKeepLengthAndAreSilent() {
        let plain = ToneMaker.wavData(frequency: 440, seconds: 4, sampleRate: 8000)
        let quiet = ToneMaker.wavData(frequency: 440, seconds: 4, sampleRate: 8000, leadSilence: 1.0, trailSilence: 1.5)
        XCTAssertEqual(quiet.count, plain.count)
        for i in 0..<8000 { XCTAssertEqual(sample(quiet, i), 0) }
        for i in (32000 - 12000)..<32000 { XCTAssertEqual(sample(quiet, i), 0) }
        var peak = 0
        for i in 8001..<20000 { peak = max(peak, abs(sample(quiet, i))) }
        XCTAssertGreaterThan(Double(peak) / 32768.0, 0.1)
    }

    func testNoQuietEdgesIsTheOldOutput() {
        let old = ToneMaker.wavData(frequency: 440, seconds: 2, sampleRate: 8000)
        let same = ToneMaker.wavData(frequency: 440, seconds: 2, sampleRate: 8000, leadSilence: 0, trailSilence: 0)
        XCTAssertEqual(old, same)
    }
}
