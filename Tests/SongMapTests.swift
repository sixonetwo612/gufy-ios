import XCTest
@testable import GufyPlayer

final class SongMapTests: XCTestCase {
    private func decode(_ json: String) throws -> SongMap {
        return try JSONDecoder().decode(SongMap.self, from: Data(json.utf8))
    }

    func testDecodesAFullMap() throws {
        let map = try decode("""
        {"version":1,"duration":212.4,"tempo":{"bpm":122.03,"steady":0.91},
         "key":{"camelot":"8A","strength":0.71,"chroma":[1,2,3,4,5,6,7,8,9,10,11,12]},
         "intro_end":15.2,"outro_start":190.0,"sections":[0.0,16.0,48.0],
         "singing":[[12.0,40.5],[60.0,90.0]],"energy":[0.42,0.55,0.6]}
        """)
        XCTAssertEqual(map.duration, 212.4)
        XCTAssertEqual(map.tempo?.bpm, 122.03)
        XCTAssertEqual(map.key?.camelot, "8A")
        XCTAssertEqual(map.introEnd, 15.2)
        XCTAssertEqual(map.outroStart, 190.0)
        XCTAssertEqual(map.sections, [0, 16, 48])
        XCTAssertEqual(map.singing?.count, 2)
        XCTAssertEqual(map.energy?.count, 3)
    }

    func testDecodesWithEverythingOptionalNullOrMissing() throws {
        let nulls = try decode(#"{"version":1,"duration":60,"tempo":null,"key":null,"intro_end":null,"outro_start":null,"sections":null,"singing":null,"energy":null}"#)
        XCTAssertNil(nulls.tempo)
        XCTAssertNil(nulls.key)
        XCTAssertNil(nulls.sections)
        XCTAssertNil(nulls.energy)
        let bare = try decode(#"{"version":1,"duration":60}"#)
        XCTAssertNil(bare.introEnd)
        XCTAssertNil(bare.singing)
        XCTAssertNil(bare.bpmText)
        XCTAssertNil(bare.keyText)
    }

    func testIgnoresUnknownFields() throws {
        let map = try decode(#"{"version":2,"duration":10,"mood":"happy","tempo":{"bpm":90,"steady":0.5,"extra":1}}"#)
        XCTAssertEqual(map.version, 2)
        XCTAssertEqual(map.tempo?.bpm, 90)
    }

    func testBpmText() {
        XCTAssertEqual(SongMap(duration: 1, tempo: .init(bpm: 122.03, steady: 1)).bpmText, "122 BPM")
        XCTAssertEqual(SongMap(duration: 1, tempo: .init(bpm: 89.6, steady: 1)).bpmText, "90 BPM")
        XCTAssertNil(SongMap(duration: 1, tempo: .init(bpm: 0, steady: 1)).bpmText)
        XCTAssertNil(SongMap(duration: 1, tempo: .init(bpm: -5, steady: 1)).bpmText)
        XCTAssertNil(SongMap(duration: 1).bpmText)
    }

    func testIsSteady() {
        XCTAssertTrue(SongMap(duration: 1, tempo: .init(bpm: 100, steady: 0.8)).isSteady)
        XCTAssertFalse(SongMap(duration: 1, tempo: .init(bpm: 100, steady: 0.79)).isSteady)
        XCTAssertFalse(SongMap(duration: 1).isSteady)
    }

    func testKeyText() {
        func map(_ code: String?) -> SongMap {
            return SongMap(duration: 1, key: code.map { SongMap.Key(camelot: $0, strength: 0.5) })
        }
        XCTAssertEqual(map("8A").keyText, "A minor · 8A")
        XCTAssertEqual(map("8a").keyText, "A minor · 8A")
        XCTAssertEqual(map("13A").keyText, "13A")
        XCTAssertNil(map(nil).keyText)
    }

    func testAllTwentyFourCamelotCodes() {
        let expected: [String: String] = [
            "1A": "A♭ minor", "1B": "B major", "2A": "E♭ minor", "2B": "F♯ major",
            "3A": "B♭ minor", "3B": "D♭ major", "4A": "F minor", "4B": "A♭ major",
            "5A": "C minor", "5B": "E♭ major", "6A": "G minor", "6B": "B♭ major",
            "7A": "D minor", "7B": "F major", "8A": "A minor", "8B": "C major",
            "9A": "E minor", "9B": "G major", "10A": "B minor", "10B": "D major",
            "11A": "F♯ minor", "11B": "A major", "12A": "D♭ minor", "12B": "E major",
        ]
        XCTAssertEqual(expected.count, 24)
        for (code, name) in expected {
            XCTAssertEqual(Camelot.keyName(code), name, code)
            XCTAssertEqual(Camelot.keyName(code.lowercased()), name, code)
        }
        XCTAssertNil(Camelot.keyName("0A"))
        XCTAssertNil(Camelot.keyName("13B"))
        XCTAssertNil(Camelot.keyName("8C"))
        XCTAssertNil(Camelot.keyName(""))
    }

    func testSectionAt() {
        let map = SongMap(duration: 100, sections: [0, 16, 48])
        XCTAssertEqual(map.section(at: 0), 0)
        XCTAssertEqual(map.section(at: 15.9), 0)
        XCTAssertEqual(map.section(at: 16), 1)
        XCTAssertEqual(map.section(at: 300), 2)
        XCTAssertNil(SongMap(duration: 100).section(at: 5))
        XCTAssertNil(SongMap(duration: 100, sections: []).section(at: 5))
        XCTAssertNil(SongMap(duration: 100, sections: [4, 20]).section(at: 3))
    }

    func testIsSingingEdges() {
        let map = SongMap(duration: 100, singing: [[12, 40.5], [60, 90]])
        XCTAssertFalse(map.isSinging(at: 11.9))
        XCTAssertTrue(map.isSinging(at: 12))
        XCTAssertTrue(map.isSinging(at: 40.4))
        XCTAssertFalse(map.isSinging(at: 40.5))
        XCTAssertTrue(map.isSinging(at: 75))
        XCTAssertFalse(SongMap(duration: 100).isSinging(at: 5))
    }

    func testFakeMapValues() {
        let map = FakeSongMap.make(duration: 200)
        XCTAssertEqual(map.bpmText, "120 BPM")
        XCTAssertTrue(map.isSteady)
        XCTAssertEqual(map.keyText, "A minor · 8A")
        XCTAssertEqual(map.introEnd, 12)
        XCTAssertEqual(map.outroStart, 180)
        XCTAssertEqual(map.sections?.count, 7)
        XCTAssertEqual(map.singing, [[14, 60], [76, 130]])
        XCTAssertEqual(map.energy?.count, 100)
        XCTAssertEqual(FakeSongMap.make(duration: 50).singing, [[14, 50]])
    }

    // Batch 9e: the server's real form, "energy" as an object with bar starts (songmap.py energy()).
    func testDecodesEnergyObjectWithStarts() throws {
        let map = try decode(#"{"version":1,"duration":60,"tempo":{"bpm":120,"steady":0.9},"energy":{"per":"bar","starts":[0.5,2.5,4.5],"values":[0.4,1.0,0.7]}}"#)
        XCTAssertEqual(map.energy, [0.4, 1.0, 0.7])
        XCTAssertEqual(map.energyStarts, [0.5, 2.5, 4.5])
        XCTAssertEqual(map.tempo?.bpm, 120)
    }

    func testEnergyObjectWithMismatchedStartsKeepsValues() throws {
        let map = try decode(#"{"version":1,"duration":60,"energy":{"per":"bar","starts":[0.5],"values":[0.4,1.0]}}"#)
        XCTAssertEqual(map.energy, [0.4, 1.0])
        XCTAssertNil(map.energyStarts)
    }

    func testOldEnergyListHasNoStarts() throws {
        let map = try decode(#"{"version":1,"duration":60,"energy":[0.1,0.2]}"#)
        XCTAssertEqual(map.energy, [0.1, 0.2])
        XCTAssertNil(map.energyStarts)
    }

    func testOddEnergyShapeIsDroppedNotFatal() throws {
        let map = try decode(#"{"version":1,"duration":60,"energy":"loud"}"#)
        XCTAssertNil(map.energy)
        XCTAssertEqual(map.duration, 60)
    }
}
