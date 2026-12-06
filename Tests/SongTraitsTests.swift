import XCTest
@testable import GufyPlayer

// Batch 5 contract: song traits from the server, keys, tempo, mood and tempo bands.
final class SongTraitsTests: XCTestCase {
    static func t(_ bpm: Double?, _ key: Int?, lufs: Double = -18) -> SongTraits {
        SongTraits(bpm: bpm, key: key, level: 0.1, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: lufs)
    }

    private func decode(_ json: String) throws -> SongTraits? {
        SongTraits(wire: try JSONDecoder().decode(SongTraits.Wire.self, from: Data(json.utf8)))
    }

    func testWireDecoding() throws {
        let full = try decode(#"{"hash":"ab","bpm":124.5,"features":{"level":0.21,"low":0.5,"mid":0.3,"high":0.2,"zcr":0.06,"key":9,"lufs":-9.5,"peak":0.98}}"#)
        XCTAssertEqual(full, SongTraits(bpm: 124.5, key: 9, level: 0.21, low: 0.5, mid: 0.3, high: 0.2, zcr: 0.06, lufs: -9.5))
        XCTAssertNil(try decode(#"{"hash":"ab","bpm":120,"features":null}"#))
        XCTAssertNil(try decode(#"{"hash":"ab","bpm":120}"#))
        XCTAssertNil(try decode(#"{"bpm":null,"features":{"level":0,"low":0,"mid":0,"high":0,"zcr":0,"key":null,"lufs":null,"peak":0}}"#))
        let odd = try decode(#"{"bpm":0,"features":{"level":0.1,"low":0.3,"mid":0.3,"high":0.3,"zcr":0.1,"key":30}}"#)
        XCTAssertNil(odd?.bpm)
        XCTAssertNil(odd?.key)
        XCTAssertNil(odd?.lufs)
        XCTAssertNotNil(odd)
    }

    func testEnergy() {
        XCTAssertEqual(Self.t(120, 0, lufs: -30).energy, 0, accuracy: 1e-9)
        XCTAssertEqual(Self.t(120, 0, lufs: -18).energy, 0.5, accuracy: 1e-9)
        XCTAssertEqual(Self.t(120, 0, lufs: -6).energy, 1, accuracy: 1e-9)
        XCTAssertEqual(Self.t(120, 0, lufs: -3).energy, 1, accuracy: 1e-9)
        XCTAssertEqual(Self.t(120, 0, lufs: -40).energy, 0, accuracy: 1e-9)
        let noLufs = SongTraits(bpm: nil, key: nil, level: 0.1, low: 0, mid: 0, high: 0, zcr: 0, lufs: nil)
        XCTAssertEqual(noLufs.energy, 10.0 / 24, accuracy: 1e-6)
        XCTAssertEqual(noLufs.brightness, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(Self.t(nil, nil).brightness, 0.2, accuracy: 1e-9)
    }

    func testCamelotAndNames() {
        XCTAssertEqual(SongTraits.camelot(key: 0), "8B")    // C
        XCTAssertEqual(SongTraits.camelot(key: 21), "8A")   // A minor
        XCTAssertEqual(SongTraits.camelot(key: 7), "9B")    // G
        XCTAssertEqual(SongTraits.camelot(key: 16), "9A")   // E minor
        XCTAssertEqual(SongTraits.camelot(key: 11), "1B")   // B
        XCTAssertEqual(SongTraits.camelot(key: 5), "7B")    // F
        XCTAssertEqual(SongTraits.camelot(key: 15), "2A")   // E flat minor
        XCTAssertNil(Self.t(120, nil).camelot)
        XCTAssertEqual(SongTraits.keyName(key: 0), "C")
        XCTAssertEqual(SongTraits.keyName(key: 21), "Am")
        XCTAssertEqual(SongTraits.keyName(key: 15), "E♭m")
        XCTAssertTrue(Self.t(120, 12).isMinor)
        XCTAssertFalse(Self.t(120, 11).isMinor)
        XCTAssertFalse(Self.t(120, nil).isMinor)
    }

    func testKeyMatchFollowsTheDesktopEngine() {
        XCTAssertEqual(KeyMatch.distance(0, 0), 0)
        XCTAssertEqual(KeyMatch.distance(0, 21), 0.2)   // C and its relative A minor
        XCTAssertEqual(KeyMatch.distance(21, 0), 0.2)
        XCTAssertEqual(KeyMatch.distance(0, 7), 0.4)    // a fifth up
        XCTAssertEqual(KeyMatch.distance(0, 5), 0.4)    // a fifth down
        XCTAssertEqual(KeyMatch.distance(21, 16), 0.4)  // A minor and E minor
        XCTAssertEqual(KeyMatch.distance(0, 6), 1)
        XCTAssertEqual(KeyMatch.distance(0, 12), 1)     // C major and C minor
        XCTAssertEqual(KeyMatch.distance(nil, 3), 0.5)
        XCTAssertEqual(KeyMatch.distance(3, nil), 0.5)
    }

    func testTempoGapCountsHalfAndDoubleTime() {
        XCTAssertEqual(TempoMatch.gap(120, 126), 0.05, accuracy: 1e-9)
        XCTAssertEqual(TempoMatch.gap(126, 120), 0.05, accuracy: 1e-9)
        XCTAssertEqual(TempoMatch.gap(120, 60), 0, accuracy: 1e-9)
        XCTAssertEqual(TempoMatch.gap(120, 240), 0, accuracy: 1e-9)
        XCTAssertEqual(TempoMatch.gap(120, 246), 0.025, accuracy: 1e-9)
        XCTAssertEqual(TempoMatch.gap(nil, 120), 0.08)
        XCTAssertEqual(TempoMatch.gap(120, 0), 0.08)
    }

    func testMoodRules() {
        XCTAssertEqual(Mood.of(Self.t(128, 0, lufs: -9)), .energetic)   // energy 0.875
        XCTAssertEqual(Mood.of(Self.t(128, 21, lufs: -9)), .intense)
        XCTAssertEqual(Mood.of(Self.t(100, 0, lufs: -9)), .chill)       // loud but slow and major
        XCTAssertEqual(Mood.of(Self.t(128, 0, lufs: -24)), .calm)       // energy 0.25
        XCTAssertEqual(Mood.of(Self.t(128, 21, lufs: -24)), .melancholy)
        XCTAssertEqual(Mood.of(Self.t(128, 21, lufs: -15)), .dark)      // energy 0.625
        XCTAssertEqual(Mood.of(Self.t(115, 0, lufs: -15)), .happy)
        XCTAssertEqual(Mood.of(Self.t(95, 0, lufs: -15)), .chill)
        XCTAssertEqual(Mood.of(Self.t(nil, 0, lufs: -15)), .happy)      // unknown tempo counts as 110
        XCTAssertEqual(Mood.of(Self.t(nil, nil, lufs: -15)), .happy)    // unknown key counts as major
    }

    func testTempoBands() {
        XCTAssertTrue(TempoBand.slow.contains(89.9))
        XCTAssertTrue(TempoBand.medium.contains(90))
        XCTAssertTrue(TempoBand.medium.contains(119.9))
        XCTAssertTrue(TempoBand.fast.contains(120))
        XCTAssertTrue(TempoBand.fast.contains(139.9))
        XCTAssertTrue(TempoBand.veryFast.contains(140))
        XCTAssertFalse(TempoBand.slow.contains(90))
        for band in TempoBand.allCases { XCTAssertFalse(band.contains(nil)) }
    }

    func testFakeTraitsAreStableAndInRange() {
        XCTAssertEqual(SongTraits.fake(id: "1001"), SongTraits.fake(id: "1001"))
        var seen = Set<SongTraits>()
        for n in 0..<200 {
            let t = SongTraits.fake(id: "\(n)")
            seen.insert(t)
            XCTAssertTrue((80..<160).contains(t.bpm ?? 0))
            XCTAssertTrue((0...23).contains(t.key ?? -1))
            XCTAssertTrue((0...1).contains(t.energy))
            XCTAssertGreaterThan(t.level, 0.0001)
        }
        XCTAssertGreaterThan(seen.count, 150)
    }
}
