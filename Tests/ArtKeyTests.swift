import XCTest
@testable import GufyPlayer

/// ART.md rule 1: album keys match tools/art_upload.py. All 8 vectors from ART.md.
final class ArtKeyTests: XCTestCase {
    private let us = "\u{1F}"

    func testAllContractVectors() {
        let vectors: [(String, String, String, String)] = [
            ("AftërLyfe (Deluxe)", "Yeat", "afterlyfedeluxe", "afterlyfe"),
            ("Up 2 Më [V1]", "Yeat", "up2mev1", "up2me"),
            ("2 Alivë (Geek Pack)", "Yeat", "2alivegeekpack", "2alive"),
            ("2093", "Yeat", "2093", "2093"),
            ("Lyfë", "Yeat", "lyfe", "lyfe"),
            ("Goodbye & Good Riddance", "Juice WRLD", "goodbyegoodriddance", "goodbyegoodriddance"),
            ("Straße", "X", "strae", "strae"),
            ("ヨット", "Yeat", "ヨット", "ヨット"),
        ]
        for (album, artist, keyAlbum, baseAlbum) in vectors {
            let artistNorm = artist == "Juice WRLD" ? "juicewrld" : artist.lowercased()
            XCTAssertEqual(ArtKey.key(album: album, artist: artist), keyAlbum + us + artistNorm, album)
            XCTAssertEqual(ArtKey.base(album: album, artist: artist), baseAlbum + us + artistNorm, album)
        }
    }

    func testDecomposedInputGivesSameKey() {
        // "ë" typed as e + U+0308 must give the same key as the precomposed form.
        XCTAssertEqual(ArtKey.key(album: "Lyfe\u{0308}", artist: "Yeat"), ArtKey.key(album: "Lyfë", artist: "Yeat"))
    }

    func testFallbackDropsWhitespace() {
        XCTAssertEqual(ArtKey.norm("ヨ ット"), "ヨット")
        XCTAssertEqual(ArtKey.norm(""), "")
    }

    func testUnclosedBracketIsKept() {
        XCTAssertEqual(ArtKey.base(album: "A (B", artist: "C"), "ab" + us + "c")
        XCTAssertEqual(ArtKey.base(album: "A [x] (y) z", artist: "C"), "az" + us + "c")
    }
}

final class ArtManifestTests: XCTestCase {
    private func asset(_ c: Character, _ extra: String = "") -> String {
        let sha = String(repeating: String(c), count: 64)
        return #"{"sha256":"\#(sha)","type":"mp4","w":752,"h":640,"alpha":"stacked","frame_ms":40,"bytes":10,"poster":null\#(extra)}"#
    }

    func testDecodesContractShapeAndMatches() throws {
        let json = """
        {"version":1,"generated":"2026-12-12T18:00:00Z","albums":[
          {"artist":"Yeat","album":"AftërLyfe (Deluxe)","keys":["afterlyfedeluxe\\u001fyeat"],"base":"afterlyfe\\u001fyeat",
           "covers":[\(asset("a"))],"alt_covers":[\(asset("b"))],
           "banner":{"scene":\(asset("c")),"art":\(asset("d")),"art_right":0.25,"dark":0.9},
           "logo":{"still":\(asset("e")),"motion":null},"era":{"title":"AftërLyfe","image":\(asset("f"))}},
          {"artist":"Yeat","album":"Lyfë","keys":["lyfe\\u001fyeat"],"base":"lyfe\\u001fyeat"}
        ]}
        """
        let m = try JSONDecoder().decode(ArtManifest.self, from: Data(json.utf8))
        XCTAssertEqual(m.version, 1)
        XCTAssertEqual(m.albums.count, 2)
        let a = try XCTUnwrap(m.entry(album: "AftërLyfe (Deluxe)", artist: "Yeat"))
        XCTAssertEqual(a.covers.first?.alpha, .stacked)
        XCTAssertEqual(a.covers.first?.frameMs, 40)
        XCTAssertEqual(a.banner?.artRight, 0.25)
        XCTAssertNil(a.logo?.motion)
        XCTAssertEqual(a.era?.title, "AftërLyfe")
        // Base match: another edition of the same album.
        XCTAssertEqual(m.entry(album: "AftërLyfe [Clean]", artist: "Yeat")?.album, "AftërLyfe (Deluxe)")
        // Optional fields missing means none.
        let b = try XCTUnwrap(m.entry(album: "Lyfë", artist: "Yeat"))
        XCTAssertTrue(b.covers.isEmpty)
        XCTAssertNil(b.banner)
        XCTAssertNil(m.entry(album: "2093", artist: "Yeat"))
        XCTAssertEqual(m.allBlobs.count, 6)
    }

    func testExactKeyBeatsEarlierBaseMatch() throws {
        let m = ArtManifest(albums: [
            ArtAlbum(artist: "Yeat", album: "Up 2 Më", keys: ["up2me\u{1F}yeat"], base: "up2me\u{1F}yeat"),
            ArtAlbum(artist: "Yeat", album: "Up 2 Më [V1]", keys: ["up2mev1\u{1F}yeat"], base: "up2me\u{1F}yeat"),
        ])
        XCTAssertEqual(m.entry(album: "Up 2 Më [V1]", artist: "Yeat")?.album, "Up 2 Më [V1]")
        XCTAssertEqual(m.entry(album: "Up 2 Më [V2]", artist: "Yeat")?.album, "Up 2 Më") // first in order
    }

    func testBadEntriesAreDroppedNotFatal() throws {
        let json = """
        {"version":1,"albums":[
          {"artist":"Yeat"},
          42,
          {"artist":"Yeat","album":"Lyfë","keys":["lyfe\\u001fyeat"],"base":"lyfe\\u001fyeat",
           "covers":[{"sha256":"nothex","type":"mp4","w":1,"h":1}, \(asset("a")), {"sha256":"\(String(repeating: "b", count: 64))","type":"gif","w":1,"h":1}],
           "banner":{"scene":{"bad":true},"dark":7}}
        ]}
        """
        let m = try JSONDecoder().decode(ArtManifest.self, from: Data(json.utf8))
        XCTAssertEqual(m.albums.count, 1)
        XCTAssertEqual(m.albums[0].covers.count, 1)
        XCTAssertNil(m.albums[0].banner?.scene)
        XCTAssertEqual(m.albums[0].banner?.dark, 1) // clamped
    }
}
