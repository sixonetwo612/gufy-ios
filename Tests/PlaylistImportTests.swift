import XCTest
@testable import GufyPlayer

// Batch 9b, B1: pins PlaylistImport (format rules in PlaylistImport.swift). Skipped until B1 builds it.
final class PlaylistImportTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until B1") }

    private func parse(_ text: String, _ fileName: String) throws -> [ImportedList] {
        try PlaylistImport.parse(data: Data(text.utf8), fileName: fileName)
    }

    func testSpotifyAccountJSON() throws {
        let json = #"""
        {"playlists":[
          {"name":"Gym","lastModifiedDate":"2024-01-01","items":[
            {"track":{"trackName":"Slamm","artistName":"Yeat","albumName":"Up 2 Me","trackUri":"spotify:track:1"}},
            {"track":null,"episode":{"episodeName":"A podcast"}}]},
          {"name":"Chill","items":[{"track":{"trackName":"Passionfruit","artistName":"Drake","albumName":"More Life"}}]}]}
        """#
        XCTAssertEqual(try parse(json, "Playlist1.json"), [
            ImportedList(name: "Gym", songs: [WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me")]),
            ImportedList(name: "Chill", songs: [WantedSong(title: "Passionfruit", artist: "Drake", album: "More Life")]),
        ])
    }

    func testAppleMusicXML() throws {
        let xml = #"""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Tracks</key><dict>
          <key>101</key><dict><key>Track ID</key><integer>101</integer><key>Name</key><string>Slamm</string>
            <key>Artist</key><string>Yeat</string><key>Album</key><string>Up 2 Me</string><key>Total Time</key><integer>169000</integer></dict>
          <key>102</key><dict><key>Track ID</key><integer>102</integer><key>Name</key><string>Passionfruit</string>
            <key>Artist</key><string>Drake</string></dict>
        </dict>
        <key>Playlists</key><array>
          <dict><key>Name</key><string>Library</string><key>Master</key><true/>
            <key>Playlist Items</key><array><dict><key>Track ID</key><integer>101</integer></dict></array></dict>
          <dict><key>Name</key><string>Music</string><key>Distinguished Kind</key><integer>4</integer>
            <key>Playlist Items</key><array><dict><key>Track ID</key><integer>101</integer></dict></array></dict>
          <dict><key>Name</key><string>Night</string><key>Playlist Items</key><array>
            <dict><key>Track ID</key><integer>102</integer></dict><dict><key>Track ID</key><integer>101</integer></dict></array></dict>
        </array></dict></plist>
        """#
        XCTAssertEqual(try parse(xml, "Night.xml"), [
            ImportedList(name: "Night", songs: [
                WantedSong(title: "Passionfruit", artist: "Drake"),
                WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me", seconds: 169),
            ]),
        ])
    }

    func testM3U() throws {
        let m3u = "#EXTM3U\n#EXTINF:185,Yeat - Slamm\n" + #"C:\Music\Yeat\Slamm.flac"# + "\n\n/music/Drake/Passionfruit.mp3\n"
        XCTAssertEqual(try parse(m3u, "road trip.m3u8"), [
            ImportedList(name: "road trip", songs: [
                WantedSong(title: "Slamm", artist: "Yeat", seconds: 185, path: #"C:\Music\Yeat\Slamm.flac"#),
                WantedSong(title: "Passionfruit", path: "/music/Drake/Passionfruit.mp3"),
            ]),
        ])
    }

    func testExportifyCSV() throws {
        let csv = """
        "Track URI","Track Name","Artist Name(s)","Album Name","Album Artist Name(s)","Track Duration (ms)"
        "spotify:track:1","Slamm","Yeat","Up 2 Me","Yeat","169000"
        "spotify:track:2","Hello, Goodbye","Earth, Wind & Fire","","","215000"
        "spotify:track:3","","Nobody","","","1000"
        """
        XCTAssertEqual(try parse(csv, "Gym.csv"), [
            ImportedList(name: "Gym", songs: [
                WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me", seconds: 169),
                WantedSong(title: "Hello, Goodbye", artist: "Earth, Wind & Fire", seconds: 215),
            ]),
        ])
    }

    func testTablePlaylistColumnMakesSeveralLists() throws {
        let tsv = "Playlist name\tTrack name\tArtist name\tAlbum\nGym\tSlamm\tYeat\tUp 2 Me\n"
            + "Chill\tPassionfruit\tDrake\tMore Life\nGym\tSorry Bout That\tYeat\t\n"
        XCTAssertEqual(try parse(tsv, "export.tsv"), [
            ImportedList(name: "Gym", songs: [
                WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me"),
                WantedSong(title: "Sorry Bout That", artist: "Yeat"),
            ]),
            ImportedList(name: "Chill", songs: [WantedSong(title: "Passionfruit", artist: "Drake", album: "More Life")]),
        ])
    }

    func testAppleMusicTextIsUTF16() throws {
        let text = "Name\tArtist\tComposer\tAlbum\tGrouping\tTime\nSlamm\tYeat\t\tUp 2 Me\t\t169\n"
        var data = Data([0xFF, 0xFE])
        data.append(text.data(using: .utf16LittleEndian)!)
        XCTAssertEqual(try PlaylistImport.parse(data: data, fileName: "Night.txt"), [
            ImportedList(name: "Night", songs: [WantedSong(title: "Slamm", artist: "Yeat", album: "Up 2 Me", seconds: 169)]),
        ])
    }

    func testYouTubeTakeoutSaysSo() {
        let csv = "Video ID,Playlist Video Creation Timestamp\nabc123XYZ,2023-01-01T00:00:00+00:00\n"
        XCTAssertThrowsError(try parse(csv, "Gym videos.csv")) { error in
            XCTAssertEqual(error as? PlaylistImportError, .youTubeIdsOnly)
        }
    }

    func testPlainLines() throws {
        let text = "1. Yeat - Slamm\n02) Drake – Passionfruit\n\n# a comment\n2 Rich [V1]\n"
        XCTAssertEqual(try parse(text, "list.txt"), [
            ImportedList(name: "list", songs: [
                WantedSong(title: "Slamm", artist: "Yeat"),
                WantedSong(title: "Passionfruit", artist: "Drake"),
                WantedSong(title: "2 Rich [V1]"),
            ]),
        ])
    }

    func testNothingReadThrowsEmpty() {
        for text in ["", "   \n# only a comment\n", "Track Name,Artist Name\n"] {
            XCTAssertThrowsError(try parse(text, "x.csv")) { error in
                XCTAssertEqual(error as? PlaylistImportError, .empty)
            }
        }
    }

    func testPastedText() {
        XCTAssertEqual(PlaylistImport.parse(text: "Yeat - Slamm\nDrake - Passionfruit\n", name: "Pasted"), [
            ImportedList(name: "Pasted", songs: [
                WantedSong(title: "Slamm", artist: "Yeat"), WantedSong(title: "Passionfruit", artist: "Drake"),
            ]),
        ])
        XCTAssertEqual(PlaylistImport.parse(text: "title,artist\nSlamm,Yeat\n", name: "Pasted"),
                       [ImportedList(name: "Pasted", songs: [WantedSong(title: "Slamm", artist: "Yeat")])])
        XCTAssertEqual(PlaylistImport.parse(text: " \n", name: "Pasted"), [])
    }

    func testDecodeText() {
        XCTAssertEqual(PlaylistImport.decodeText(Data([0xEF, 0xBB, 0xBF, 0x48, 0x69])), "Hi")
        XCTAssertEqual(PlaylistImport.decodeText(Data([0xFE, 0xFF, 0x00, 0x48, 0x00, 0x69])), "Hi")
        XCTAssertEqual(PlaylistImport.decodeText(Data([0xFF, 0xFE, 0x48, 0x00, 0x69, 0x00])), "Hi")
        XCTAssertEqual(PlaylistImport.decodeText(Data([0x43, 0x61, 0x66, 0xE9])), "Café")
        XCTAssertEqual(PlaylistImport.decodeText(Data("Café".utf8)), "Café")
    }
}
