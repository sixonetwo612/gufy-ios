import XCTest
@testable import GufyPlayer

final class OwnMotionCoversTests: XCTestCase {
    private func entry(_ id: String, _ artist: String, _ album: String) -> OwnMotionIndex.Entry {
        return OwnMotionIndex.Entry(id: id, artist: artist, album: album, square: true, tall: true)
    }

    // MARK: decoding

    func testDecodeIgnoresUnknownFields() throws {
        let json = #"{"version":1,"extra":5,"covers":[{"id":"0123456789abcdef","artist":"Yeat","album":"2093","square":true,"tall":false,"more":"x"}]}"#
        let index = try JSONDecoder().decode(OwnMotionIndex.self, from: Data(json.utf8))
        XCTAssertEqual(index.version, 1)
        XCTAssertEqual(index.covers.count, 1)
        XCTAssertEqual(index.covers[0].album, "2093")
        XCTAssertTrue(index.covers[0].square)
        XCTAssertFalse(index.covers[0].tall)
    }

    func testDecodeDropsBadIds() throws {
        let json = #"""
        {"version":1,"covers":[
         {"id":"0123456789abcdef","artist":"A","album":"B","square":true,"tall":true},
         {"id":"0123456789ABCDEF","artist":"A","album":"B","square":true,"tall":true},
         {"id":"0123456789abcde","artist":"A","album":"B","square":true,"tall":true},
         {"id":"0123456789abcdefg","artist":"A","album":"B","square":true,"tall":true},
         {"id":"../../etc/passwd!!","artist":"A","album":"B","square":true,"tall":true},
         {"artist":"no id","album":"B","square":true,"tall":true}]}
        """#
        let index = try JSONDecoder().decode(OwnMotionIndex.self, from: Data(json.utf8))
        XCTAssertEqual(index.covers.map { $0.id }, ["0123456789abcdef"])
    }

    func testDecodeEmptyList() throws {
        let index = try JSONDecoder().decode(OwnMotionIndex.self, from: Data(#"{"version":1,"covers":[]}"#.utf8))
        XCTAssertTrue(index.covers.isEmpty)
    }

    // MARK: normalize

    func testNormalize() {
        XCTAssertEqual(OwnMotionIndex.normalize("Lyfë"), "lyfe")
        XCTAssertEqual(OwnMotionIndex.normalize("  2093 "), "2093")
        XCTAssertEqual(OwnMotionIndex.normalize("A  B\tC"), "a b c")
        XCTAssertEqual(OwnMotionIndex.normalize("ＡＢ"), "ab")
        XCTAssertEqual(OwnMotionIndex.normalize("   "), "")
    }

    // MARK: match

    private var index: OwnMotionIndex {
        OwnMotionIndex(version: 1, covers: [
            entry("0000000000000001", "Yeat", "2093"),
            entry("0000000000000002", "Yeat", "Lyfë"),
            entry("0000000000000003", "Artist One", "Up 2 Më"),
            entry("0000000000000004", "Artist Two", "Up 2 Më"),
        ])
    }

    func testMatchArtistAndAlbum() {
        XCTAssertEqual(index.match(artist: "Yeat", album: "2093 ")?.id, "0000000000000001")
        XCTAssertEqual(index.match(artist: "yeat", album: "LYFË")?.id, "0000000000000002")
    }

    func testMatchPicksRightArtistWhenAlbumNameIsShared() {
        XCTAssertEqual(index.match(artist: "Artist Two", album: "up 2 me")?.id, "0000000000000004")
    }

    func testMatchAlbumOnlyWhenUnique() {
        XCTAssertEqual(index.match(artist: nil, album: "2093")?.id, "0000000000000001")
        XCTAssertEqual(index.match(artist: "Someone Else", album: "2093")?.id, "0000000000000001")
    }

    func testMatchAmbiguousAlbumIsNil() {
        XCTAssertNil(index.match(artist: "Other", album: "Up 2 Më"))
        XCTAssertNil(index.match(artist: nil, album: "Up 2 Më"))
    }

    func testMatchEmptyOrUnknownAlbumIsNil() {
        XCTAssertNil(index.match(artist: "Yeat", album: ""))
        XCTAssertNil(index.match(artist: "Yeat", album: "   "))
        XCTAssertNil(index.match(artist: "Yeat", album: "Nothing"))
    }

    // MARK: priority

    func testInAppSquare() {
        XCTAssertEqual(MotionSourcePick.inAppSquare(own: true, apple: true), .own)
        XCTAssertEqual(MotionSourcePick.inAppSquare(own: true, apple: false), .own)
        XCTAssertEqual(MotionSourcePick.inAppSquare(own: false, apple: true), .apple)
        XCTAssertEqual(MotionSourcePick.inAppSquare(own: false, apple: false), .none)
    }

    func testLockTall() {
        XCTAssertEqual(MotionSourcePick.lockTall(apple: true, own: true, canMake: true), .apple)
        XCTAssertEqual(MotionSourcePick.lockTall(apple: true, own: false, canMake: true), .apple)
        XCTAssertEqual(MotionSourcePick.lockTall(apple: false, own: true, canMake: true), .own)
        XCTAssertEqual(MotionSourcePick.lockTall(apple: false, own: false, canMake: true), .phoneMade)
        XCTAssertEqual(MotionSourcePick.lockTall(apple: false, own: false, canMake: false), .none)
    }

    func testLockSquare() {
        XCTAssertEqual(MotionSourcePick.lockSquare(own: true, apple: true), .own)
        XCTAssertEqual(MotionSourcePick.lockSquare(own: false, apple: true), .apple)
        XCTAssertEqual(MotionSourcePick.lockSquare(own: false, apple: false), .none)
    }

    // MARK: refresh gap

    func testRefreshIsDue() {
        let now = Date()
        XCTAssertTrue(OwnMotionRefresh.isDue(last: nil, now: now))
        XCTAssertFalse(OwnMotionRefresh.isDue(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(OwnMotionRefresh.isDue(last: now.addingTimeInterval(-6 * 3600), now: now))
        XCTAssertTrue(OwnMotionRefresh.isDue(last: now.addingTimeInterval(3600), now: now))   // clock moved back
    }
}
