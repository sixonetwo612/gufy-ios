import XCTest
@testable import GufyPlayer

// Batch 9b, B2: pins HistoryImport and ImportTime (rules in HistoryImport.swift). Skipped until B2 builds them.
final class HistoryImportTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B2") }

    // 2021-01-31 12:34:56 UTC
    private let t0 = 1_612_096_496.0

    private func parse(_ text: String, _ fileName: String) -> HistoryParsed {
        HistoryImport.parse(data: Data(text.utf8), fileName: fileName)
    }

    private func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

    func testImportTime() {
        XCTAssertEqual(ImportTime.parse("1612096496"), date(t0))
        XCTAssertEqual(ImportTime.parse("1612096496000"), date(t0))
        XCTAssertEqual(ImportTime.parse("2021-01-31T12:34:56Z"), date(t0))
        XCTAssertEqual(ImportTime.parse("2021-01-31T12:34:56+00:00"), date(t0))
        XCTAssertEqual(ImportTime.parse("2021-01-31T14:34:56+02:00"), date(t0))
        XCTAssertEqual(ImportTime.parse("2021-01-31T12:34:56.789Z")!.timeIntervalSince1970, t0 + 0.789, accuracy: 0.01)
        XCTAssertEqual(ImportTime.parse("2021-01-31 12:34"), date(t0 - 56))
        XCTAssertEqual(ImportTime.parse("2021-01-31 12:34:56"), date(t0))
        XCTAssertEqual(ImportTime.parse("31 Jan 2021 12:34"), date(t0 - 56))
        XCTAssertEqual(ImportTime.parse("31 Jan 2021, 12:34"), date(t0 - 56))
        XCTAssertNil(ImportTime.parse("1850-01-01 00:00"))
        XCTAssertNil(ImportTime.parse("abc"))
        XCTAssertNil(ImportTime.parse(""))
    }

    func testSpotifyExtended() {
        let json = #"""
        [{"ts":"2021-01-31T12:34:56Z","ms_played":169000,"master_metadata_track_name":"Slamm",
          "master_metadata_album_artist_name":"Yeat","master_metadata_album_album_name":"Up 2 Me"},
         {"ts":"2021-01-31T12:40:00Z","ms_played":5000,"master_metadata_track_name":"Woah",
          "master_metadata_album_artist_name":"Yeat","master_metadata_album_album_name":"Up 2 Me"},
         {"ts":"2021-01-31T13:00:00Z","ms_played":600000,"master_metadata_track_name":null,"episode_name":"Pod"},
         {"ts":"not a date","ms_played":100000,"master_metadata_track_name":"X",
          "master_metadata_album_artist_name":"Y","master_metadata_album_album_name":"Z"}]
        """#
        let parsed = parse(json, "Streaming_History_Audio_2021.json")
        XCTAssertEqual(parsed.plays, [ImportedPlay(start: date(t0 - 169), title: "Slamm", artist: "Yeat",
                                                   album: "Up 2 Me", ms: 169_000)])
        XCTAssertEqual(parsed.short, 1)
        XCTAssertEqual(parsed.skipped, 2)
    }

    func testSpotifyYearly() {
        let json = #"[{"endTime":"2021-01-31 12:34","artistName":"Drake","trackName":"Passionfruit","msPlayed":298000}]"#
        XCTAssertEqual(parse(json, "StreamingHistory0.json").plays,
                       [ImportedPlay(start: date(t0 - 56 - 298), title: "Passionfruit", artist: "Drake", ms: 298_000)])
    }

    func testListenBrainzLinesAndWrapped() {
        let lines = #"""
        {"listened_at":1612096496,"track_metadata":{"track_name":"Slamm","artist_name":"Yeat","release_name":"Up 2 Me","additional_info":{"duration_ms":169000}}}
        {"listened_at":1612096800,"track_metadata":{"track_name":"Woah","artist_name":"Yeat","additional_info":{"duration":20}}}
        {"listened_at":1612097000,"track_metadata":{"track_name":"Get Busy","artist_name":"Yeat"}}
        """#
        let parsed = parse(lines, "listens.jsonl")
        XCTAssertEqual(parsed.plays, [
            ImportedPlay(start: date(t0), title: "Slamm", artist: "Yeat", album: "Up 2 Me", ms: 169_000),
            ImportedPlay(start: date(1_612_097_000), title: "Get Busy", artist: "Yeat"),
        ])
        XCTAssertEqual(parsed.short, 1)
        let wrapped = #"{"payload":{"count":1,"listens":[{"listened_at":1612096496,"track_metadata":{"track_name":"Slamm","artist_name":"Yeat"}}]}}"#
        XCTAssertEqual(parse(wrapped, "listens.json").plays, [ImportedPlay(start: date(t0), title: "Slamm", artist: "Yeat")])
    }

    func testLastFmCSV() {
        let headerless = "Yeat,Up 2 Me,Slamm,31 Jan 2021 12:34\nDrake,,Passionfruit,\"31 Jan 2021, 12:40\"\n"
        XCTAssertEqual(parse(headerless, "lastfm.csv").plays, [
            ImportedPlay(start: date(t0 - 56), title: "Slamm", artist: "Yeat", album: "Up 2 Me"),
            ImportedPlay(start: date(t0 - 56 + 360), title: "Passionfruit", artist: "Drake"),
        ])
        let headed = "Artist;Album;Track;uts\nYeat;Up 2 Me;Slamm;1612096496000\nYeat;;;1612096496\n"
        let parsed = parse(headed, "scrobbles.csv")
        XCTAssertEqual(parsed.plays, [ImportedPlay(start: date(t0), title: "Slamm", artist: "Yeat", album: "Up 2 Me")])
        XCTAssertEqual(parsed.skipped, 1)
    }

    func testUnknownFileIsEmpty() {
        XCTAssertEqual(parse("hello there", "notes.json").plays, [])
        XCTAssertEqual(parse("", "x.csv"), HistoryParsed())
    }

    // MARK: prepare

    private func track(_ key: String, _ title: String, _ artist: String) -> Track {
        Track(key: key, title: title, artist: artist, albumKey: "album" + key)
    }

    private func play(_ title: String, _ artist: String, _ start: Int, ms: Int? = 169_000) -> ImportedPlay {
        ImportedPlay(start: date(Double(start)), title: title, artist: artist, ms: ms)
    }

    private func record(_ time: Int, _ key: String, _ artist: String, _ seconds: Int) -> PlayRecord {
        PlayRecord(time: time, track: key, album: "album" + key, artist: artist, seconds: seconds, imported: true)
    }

    func testPrepareMatchesDedupesAndSorts() {
        let tracks = [track("1", "Slamm", "Yeat"), track("2", "Passionfruit", "Drake")]
        let existing = [PlayRecord(time: 1000, track: "1", album: "album1", artist: "Yeat", seconds: 169)]
        let summary = HistoryImport.prepare(plays: [
            play("Slamm", "Yeat", 1100),                       // within 120 s of the play already here
            play("Slamm", "Yeat", 1120),                       // still within (120 counts)
            play("Slamm", "Yeat", 1121),                       // new
            play("Slamm", "Yeat", 1121),                       // the same play twice in the files
            play("Passionfruit - Remastered", "Drake", 500, ms: nil),
            play("Nope", "Yeat", 2000),
            play("Slamm", "Drake", 3000),
            play("Slamm", "Yeat", 5000, ms: 999_999_999),
            play("Slamm", "Yeat", 6000, ms: 400),
        ], tracks: tracks, existing: existing)
        XCTAssertEqual(summary.records, [
            record(500, "2", "Drake", 180),
            record(1121, "1", "Yeat", 169),
            record(5000, "1", "Yeat", HistoryImport.longestSeconds),
            record(6000, "1", "Yeat", 1),
        ])
        XCTAssertEqual(summary.alreadyHere, 3)
        XCTAssertEqual(summary.notInLibrary, 2)
    }

    func testImportedPlaysCountAsExistingNextTime() {
        let tracks = [track("1", "Slamm", "Yeat")]
        let first = HistoryImport.prepare(plays: [play("Slamm", "Yeat", 1000)], tracks: tracks, existing: [])
        let again = HistoryImport.prepare(plays: [play("Slamm", "Yeat", 1060)], tracks: tracks, existing: first.records)
        XCTAssertEqual(again.records, [])
        XCTAssertEqual(again.alreadyHere, 1)
    }

    func testPrepareIsFastAtScale() {
        let tracks = (0..<20_000).map { track("\($0)", "Song \($0)", "Artist \($0 % 700)") }
        let existing = (0..<100_000).map {
            PlayRecord(time: $0 * 300, track: "\($0 % 20_000)", album: "a", artist: "x", seconds: 100)
        }
        let plays = (0..<200_000).map { i in play("Song \(i % 20_000)", "Artist \((i % 20_000) % 700)", i * 150 + 7) }
        let start = Date()
        let summary = HistoryImport.prepare(plays: plays, tracks: tracks, existing: existing)
        XCTAssertEqual(summary.records.count + summary.alreadyHere + summary.notInLibrary, 200_000)
        XCTAssertEqual(summary.notInLibrary, 0)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }
}
