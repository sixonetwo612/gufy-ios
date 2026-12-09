import XCTest
@testable import GufyPlayer

// Batch 9d, L1: pins SongDNAMath. Skipped until L1 builds it (remove the skip line in setUpWithError).
final class SongDNATests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9d L1: SongDNAMath not built yet")
    }

    private func traits(bpm: Double?, key: Int?, lufs: Double?) -> SongTraits {
        SongTraits(bpm: bpm, key: key, level: 0.1, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: lufs)
    }

    private func close(_ a: [Double], _ b: [Double], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, file: file, line: line)
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 1e-9, file: file, line: line) }
    }

    func testShape() {
        close(SongDNAMath.shape([1, 2, 3, 4, 5, 6, 7, 8], points: 4), [1.5, 3.5, 5.5, 7.5])
        close(SongDNAMath.shape([0.2, 0.8], points: 4), [0.2, 0.2, 0.8, 0.8])
        close(SongDNAMath.shape([0.5], points: 4), [0.5, 0.5, 0.5, 0.5])
        XCTAssertEqual(SongDNAMath.shape([], points: 4), [])
        XCTAssertEqual(SongDNAMath.shape(Array(repeating: 0.3, count: 100), points: 32).count, 32)
    }

    func testShapeWord() {
        XCTAssertEqual(SongDNAMath.shapeWord([0.5, 0.52, 0.55]), "Even all the way")
        XCTAssertEqual(SongDNAMath.shapeWord([0.1, 0.5, 0.9]), "Builds up")
        XCTAssertEqual(SongDNAMath.shapeWord([0.9, 0.5, 0.1]), "Winds down")
        XCTAssertEqual(SongDNAMath.shapeWord([0.2, 0.8, 0.25]), "Peaks in the middle")
        XCTAssertEqual(SongDNAMath.shapeWord([0.5, 0.2, 0.6]), "Rises and falls")
        XCTAssertNil(SongDNAMath.shapeWord([0.4, 0.6]))
        XCTAssertNil(SongDNAMath.shapeWord([]))
    }

    func testFromMap() {
        let map = SongMap(duration: 200, tempo: .init(bpm: 127.6, steady: 0.9), key: .init(camelot: "8a", strength: 0.7),
                          energy: [0.2, 0.4, 0.6, 0.8])
        let dna = SongDNAMath.make(map: map, traits: nil)
        XCTAssertEqual(dna.bpm, 128)
        XCTAssertEqual(dna.steady, true)
        XCTAssertEqual(dna.camelot, "8A")
        XCTAssertEqual(dna.keyName, "A minor")
        XCTAssertNil(dna.mood)
        XCTAssertEqual(dna.energy ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(dna.peak ?? -1, 0.8, accuracy: 1e-9)
        XCTAssertEqual(dna.shape.count, SongDNAMath.shapePoints)
        XCTAssertEqual(dna.shapeWord, "Builds up")
    }

    func testEnergyIsClamped() {
        let map = SongMap(duration: 100, energy: [1.5, -0.5])
        let dna = SongDNAMath.make(map: map, traits: nil)
        XCTAssertEqual(dna.energy ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(dna.peak ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertTrue(dna.shape.allSatisfy { (0...1).contains($0) })
    }

    func testFromTraitsOnly() {
        let t = traits(bpm: 99.5, key: 21, lufs: -18)
        let dna = SongDNAMath.make(map: nil, traits: t)
        XCTAssertEqual(dna.bpm, 100)
        XCTAssertNil(dna.steady)
        XCTAssertEqual(dna.camelot, "8A")
        XCTAssertEqual(dna.keyName, "A minor")
        XCTAssertEqual(dna.mood, Mood.of(t))
        XCTAssertEqual(dna.energy ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertNil(dna.peak)
        XCTAssertEqual(dna.shape, [])
        XCTAssertNil(dna.shapeWord)
    }

    func testMapWinsOverTraits() {
        let map = SongMap(duration: 100, tempo: .init(bpm: 90, steady: 0.5), key: .init(camelot: "9B", strength: 0.5))
        let dna = SongDNAMath.make(map: map, traits: traits(bpm: 140, key: 0, lufs: -6))
        XCTAssertEqual(dna.bpm, 90)
        XCTAssertEqual(dna.steady, false)
        XCTAssertEqual(dna.camelot, "9B")
        XCTAssertEqual(dna.keyName, "G major")
        XCTAssertEqual(dna.energy ?? -1, 1.0, accuracy: 1e-9)   // no map energy list: the traits' energy
    }

    func testNothingKnown() {
        let dna = SongDNAMath.make(map: nil, traits: nil)
        XCTAssertNil(dna.bpm); XCTAssertNil(dna.keyName); XCTAssertNil(dna.camelot); XCTAssertNil(dna.energy)
        XCTAssertEqual(dna.shape, [])
    }
}
