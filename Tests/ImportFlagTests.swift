import XCTest
@testable import GufyPlayer

// Batch 9b: the `imported` flag on PlayRecord and the imported counts in the archive stay invisible to old data.
final class ImportFlagTests: XCTestCase {
    func testOldLineDecodesAsOwnPlay() throws {
        let line = #"{"t":100,"k":"1","a":"2","r":"A","s":30}"#
        let record = try JSONDecoder().decode(PlayRecord.self, from: Data(line.utf8))
        XCTAssertNil(record.imported)
        XCTAssertEqual(record.time, 100)
    }

    func testOwnPlayIsWrittenWithoutFlag() throws {
        let record = PlayRecord(time: 100, track: "1", album: "2", artist: "A", seconds: 30)
        let text = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        XCTAssertFalse(text.contains(#""i""#))
    }

    func testImportedFlagRoundTrips() throws {
        let record = PlayRecord(time: 100, track: "1", album: "2", artist: "A", seconds: 30, imported: true)
        let data = try JSONEncoder().encode(record)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""i":true"#))
        XCTAssertEqual(try JSONDecoder().decode(PlayRecord.self, from: data), record)
    }

    func testOldArchiveDecodes() throws {
        let json = #"{"rows":[{"track":"1","album":"2","artist":"A","plays":3,"seconds":90}],"days":["2024-01-01"]}"#
        let archive = try JSONDecoder().decode(HistoryArchive.self, from: Data(json.utf8))
        XCTAssertNil(archive.importedDays)
        XCTAssertNil(archive.rows[0].importedPlays)
        XCTAssertEqual(archive.plays, 3)
    }
}
