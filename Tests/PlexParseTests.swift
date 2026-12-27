import XCTest
@testable import GufyPlayer

final class PlexParseTests: XCTestCase {
    private func json(_ text: String) throws -> Any {
        return try PlexParse.object(from: Data(text.utf8))
    }

    func testTrackIsReadFromPlexJSON() throws {
        let track = try XCTUnwrap(PlexParse.track(try json(Fixtures.track)))
        XCTAssertEqual(track.key, "4521")
        XCTAssertEqual(track.title, "Gold Fronts")
        XCTAssertEqual(track.artist, "Some Artist")
        XCTAssertEqual(track.trackArtist, "Some Artist & Friend")
        XCTAssertEqual(track.album, "Second Album")
        XCTAssertEqual(track.albumKey, "88")
        XCTAssertEqual(track.number, 3)
        XCTAssertEqual(track.disc, 1)
        XCTAssertEqual(track.durationMs, 183_500)
        XCTAssertEqual(track.part, "/library/parts/9/1/file.flac")
        XCTAssertEqual(track.container, "flac")
        XCTAssertEqual(track.codec, "flac")
        XCTAssertEqual(track.bitrate, 900)
        XCTAssertEqual(track.bitDepth, 16)
        XCTAssertEqual(track.samplingRate, 44_100)
        XCTAssertEqual(track.thumb, "/library/metadata/88/thumb/1")
        XCTAssertEqual(track.year, 2021)
        XCTAssertEqual(track.addedAt, 1_700_000_000)
        XCTAssertEqual(track.genre, "Hip-Hop; Trap")
    }

    func testLastPlayDate() throws {
        let media = #""Media": [{"Part": [{"key": "/k"}]}]"#
        let played = try json(#"{"ratingKey": "1", "title": "a", "lastViewedAt": 1700000500, "# + media + "}")
        XCTAssertEqual(PlexParse.track(played)?.lastViewedAt, 1_700_000_500)
        let never = try json(#"{"ratingKey": "1", "title": "a", "# + media + "}")
        XCTAssertNotNil(PlexParse.track(never))
        XCTAssertNil(PlexParse.track(never)?.lastViewedAt)
    }

    func testTrackWithoutFileOrTitleIsSkipped() throws {
        XCTAssertNil(PlexParse.track(try json(#"{"ratingKey": "1", "title": "No file"}"#)))
        XCTAssertNil(PlexParse.track(try json(#"{"ratingKey": "1", "Media": [{"Part": [{"key": "/k"}]}]}"#)))
    }

    func testOddYearIsDroppedAndAlbumYearUsed() throws {
        let odd = try XCTUnwrap(PlexParse.track(try json(#"{"ratingKey": "1", "title": "A", "year": 1, "Media": [{"Part": [{"key": "/k"}]}]}"#)))
        XCTAssertNil(odd.year)
        let parent = try XCTUnwrap(PlexParse.track(try json(#"{"ratingKey": "1", "title": "A", "parentYear": 1999, "Media": [{"Part": [{"key": "/k"}]}]}"#)))
        XCTAssertEqual(parent.year, 1999)
        XCTAssertEqual(parent.genre, "")
    }

    func testInvalidUTF8IsReplacedNotRejected() throws {
        var bytes = Data(#"{"ratingKey": "1", "title": "Caf"#.utf8)
        bytes.append(0xE9) // Windows-1252 "é", not valid UTF-8
        bytes.append(contentsOf: Array(#"", "Media": [{"Part": [{"key": "/k"}]}]}"#.utf8))
        let track = try XCTUnwrap(PlexParse.track(try PlexParse.object(from: bytes)))
        XCTAssertTrue(track.title.hasPrefix("Caf"))
        XCTAssertEqual(track.title.count, 4)
    }

    func testPinAndToken() throws {
        XCTAssertEqual(PlexParse.pin(try json(Fixtures.pin)), PlexPin(id: 123456, code: "abcd1234efgh"))
        XCTAssertNil(PlexParse.authToken(try json(Fixtures.pin)))
        XCTAssertEqual(PlexParse.authToken(try json(Fixtures.pinApproved)), "fake-account-token")
        XCTAssertNil(PlexParse.authToken(try json(#"{"authToken": ""}"#)))
    }

    // On the server's network its local addresses come first, from elsewhere its public one; the relay is last.
    func testServerAddressOrder() throws {
        let list = try XCTUnwrap(try json(Fixtures.resources) as? [Any])
        let home = try XCTUnwrap(PlexParse.listedServer(list[0], accountToken: "account"))
        XCTAssertEqual(home.connections, [
            "https://lan-one.example.invalid:32400",
            "https://public.example.invalid:32400",
            "https://relay.example.invalid:8443",
        ])
        XCTAssertEqual(home.local, [true, false, false])
        XCTAssertEqual(home.token, "fake-server-token")
        XCTAssertEqual(home.machine, "machine-a")

        let friend = try XCTUnwrap(PlexParse.listedServer(list[1], accountToken: "account"))
        XCTAssertEqual(friend.connections, [
            "https://friend-public.example.invalid:32400",
            "https://friend-lan.example.invalid:32400",
        ])
        XCTAssertEqual(friend.token, "account", "no token of its own: the account's is used")

        XCTAssertNil(PlexParse.listedServer(list[2], accountToken: "account"), "only servers")
    }

    func testMusicSectionsOnly() throws {
        XCTAssertEqual(PlexParse.musicSections(try json(Fixtures.sections)), ["4", "7"])
    }

    func testPlaylistsAndItems() throws {
        let list = PlexParse.playlistList(try json(Fixtures.playlists))
        XCTAssertEqual(list.map { $0.key }, ["500", "501"])
        XCTAssertEqual(list.map { $0.title }, ["Road Trip", "Broken List"])
        XCTAssertEqual(PlexParse.playlistItems(try json(Fixtures.playlistItems)).map { $0.title }, ["One", "Two"])
    }

    func testCoverThumbFallsBack() throws {
        XCTAssertEqual(PlexParse.coverThumb(try json(Fixtures.metadata)), "/library/metadata/4521/thumb/2")
        XCTAssertNil(PlexParse.coverThumb(try json(#"{"MediaContainer": {}}"#)))
    }

    func testMachineIdentifier() throws {
        XCTAssertEqual(PlexParse.machineIdentifier(try json(Fixtures.identity("machine-a"))), "machine-a")
    }
}
