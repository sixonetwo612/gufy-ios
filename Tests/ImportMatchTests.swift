import XCTest
@testable import GufyPlayer

// Batch 9b, B1: pins ImportMatch (rules in ImportMatch.swift). Skipped until B1 builds it.
final class ImportMatchTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B1") }

    private func track(_ key: String, _ title: String, artist: String = "Yeat", trackArtist: String = "",
                       album: String = "", ms: Int? = nil, codec: String = "mp3", file: String? = nil) -> Track {
        Track(key: key, title: title, artist: artist, trackArtist: trackArtist, album: album, albumKey: "a" + key,
              durationMs: ms, part: "/library/parts/\(key)/file.mp3", codec: codec, file: file)
    }

    func testTitleKey() {
        XCTAssertEqual(ImportMatch.titleKey("Slamm [V2]"), "slamm")
        XCTAssertEqual(ImportMatch.titleKey("Café (Live)"), "cafe")
        XCTAssertEqual(ImportMatch.titleKey("Up 2 Me"), "up2me")
        XCTAssertEqual(ImportMatch.titleKey("Woah V2"), "woah")
        XCTAssertEqual(ImportMatch.titleKey("Song Version 3"), "song")
        XCTAssertEqual(ImportMatch.titleKey("Song ver. 2"), "song")
        XCTAssertEqual(ImportMatch.titleKey("Line One\nline two"), "lineone")
        XCTAssertEqual(ImportMatch.titleKey("V2"), "v2")
        XCTAssertEqual(ImportMatch.titleKey(""), "")
    }

    func testTitleKeys() {
        XCTAssertEqual(ImportMatch.titleKeys("Slamm - 2023 Remaster"), ["slamm2023remaster", "slamm"])
        XCTAssertEqual(ImportMatch.titleKeys("Slamm"), ["slamm"])
        XCTAssertEqual(ImportMatch.titleKeys("(x) - Song"), ["song"])
        XCTAssertEqual(ImportMatch.titleKeys("A - B - C"), ["abc", "a"])
    }

    func testArtistMatches() {
        let yeat = track("1", "Slamm")
        XCTAssertTrue(ImportMatch.artistMatches(yeat, artist: "yeat"))
        XCTAssertTrue(ImportMatch.artistMatches(yeat, artist: ""))
        XCTAssertTrue(ImportMatch.artistMatches(yeat, artist: "Yeat, Drake"))
        XCTAssertFalse(ImportMatch.artistMatches(yeat, artist: "Drake"))
        let duo = track("2", "Song", artist: "Various Artists", trackArtist: "Future & Metro Boomin")
        XCTAssertTrue(ImportMatch.artistMatches(duo, artist: "Metro Boomin"))
        XCTAssertTrue(ImportMatch.artistMatches(track("3", "X", artist: "Beyoncé"), artist: "BEYONCE"))
    }

    func testScoreLengthAlbumAndLossless() {
        let t1 = track("1", "Slamm", ms: 180_000)
        let t2 = track("2", "Slamm", album: "Up 2 Me", ms: 182_000, codec: "FLAC")
        let t3 = track("3", "Slamm", ms: 300_000)
        let index = ImportMatch.Index(tracks: [t1, t2, t3])
        let found = index.match([
            WantedSong(title: "Slamm", artist: "Yeat", seconds: 181),            // 99 vs 99 + 2 lossless
            WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me (Deluxe)"), // +5 album +2 lossless
            WantedSong(title: "Slamm", artist: "Yeat", seconds: 300),            // only t3 within 25 s
            WantedSong(title: "Slamm", artist: "Yeat", seconds: 400),            // all too far
            WantedSong(title: "Slamm - 2023 Remaster", artist: "Yeat", seconds: 180),
            WantedSong(title: "Slamm", artist: "Drake"),
            WantedSong(title: "Nope", artist: "Yeat"),
        ])
        XCTAssertEqual(found.map { $0?.key }, ["2", "2", "3", nil, "1", nil, nil])
    }

    func testTieKeepsFirstTrack() {
        let index = ImportMatch.Index(tracks: [track("1", "Same"), track("2", "Same"), track("3", "Same")])
        XCTAssertEqual(index.match([WantedSong(title: "same", artist: "Yeat")]).first??.key, "1")
    }

    func testPathWins() {
        let byFile = track("9", "Totally Different", artist: "Someone", file: "/data/Music/Yeat/Up 2 Me/03 Slamm.flac")
        let byTitle = track("1", "Slamm", ms: 180_000)
        let index = ImportMatch.Index(tracks: [byTitle, byFile])
        let found = index.match([
            WantedSong(title: "Slamm", artist: "Yeat", seconds: 180, path: #"C:\Users\me\Music\Up 2 Me\03 Slamm.flac"#),
            WantedSong(title: "Slamm", artist: "Yeat", seconds: 180, path: "/elsewhere/other/03 Slamm.flac"),
        ])
        XCTAssertEqual(found.map { $0?.key }, ["9", "1"])
    }

    func testBigLibraryIsFast() {
        let tracks = (0..<20_000).map { track("\($0)", "Song \($0)", artist: "Artist \($0 % 500)", ms: 200_000) }
        let songs = (0..<5_000).map { WantedSong(title: "Song \($0 * 3)", artist: "Artist \(($0 * 3) % 500)", seconds: 200) }
        let start = Date()
        let found = ImportMatch.Index(tracks: tracks).match(songs)
        XCTAssertEqual(found.compactMap { $0 }.count, 5_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }
}
