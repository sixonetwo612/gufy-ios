import XCTest
@testable import GufyPlayer

final class AppleMotionTests: XCTestCase {
    func testNamesAreComparedPlainly() {
        XCTAssertEqual(AppleMotion.plainName("Talk 2 Me - Single"), "talk2me")
        XCTAssertEqual(AppleMotion.plainName("2093 (Deluxe)"), "2093")
        XCTAssertEqual(AppleMotion.plainName("Café [Remastered] - EP"), "cafe")
        XCTAssertTrue(AppleMotion.sameName("2093 (Deluxe)", "2093"))
        XCTAssertFalse(AppleMotion.sameName("", ""))
        XCTAssertTrue(AppleMotion.sameArtist("Yeat & Someone", "Yeat"))
        XCTAssertTrue(AppleMotion.sameArtist("Yeat feat. Someone", "Yeat"))
        XCTAssertFalse(AppleMotion.sameArtist("Somebody", "Yeat"))
    }

    func testTheOneResultThatIsTheAlbumIsPickedAndANearMissIsNot() {
        let json = Data("""
        {"results": [
          {"artistName": "Someone Else", "collectionName": "Talk 2 Me - Single", "collectionViewUrl": "https://music.apple.com/us/album/talk-2-me-single/1?uo=4"},
          {"artistName": "Yeat", "collectionName": "2093", "collectionViewUrl": "https://music.apple.com/us/album/2093/1234567?uo=4"},
          {"artistName": "Yeat", "collectionName": "2093 (Deluxe)", "collectionViewUrl": "https://music.apple.com/us/album/2093-deluxe/7654321"}
        ]}
        """.utf8)
        XCTAssertEqual(AppleMotion.pickAlbum(searchJSON: json, artist: "Yeat", album: "2093"),
                       "https://music.apple.com/us/album/2093/1234567")
        XCTAssertEqual(AppleMotion.pickAlbum(searchJSON: json, artist: "Yeat & Someone", album: "2093 (Deluxe)"),
                       "https://music.apple.com/us/album/2093-deluxe/7654321")
        XCTAssertNil(AppleMotion.pickAlbum(searchJSON: json, artist: "Yeat", album: "Up 2 Me"))
        XCTAssertNil(AppleMotion.pickAlbum(searchJSON: json, artist: "Somebody", album: "2093"))
        XCTAssertNil(AppleMotion.pickAlbum(searchJSON: Data("not json".utf8), artist: "Yeat", album: "2093"))
    }

    func testSeveralEditionsExactFirstThenStoreOrderMaxThree() {
        let json = Data("""
        {"results": [
          {"artistName": "Taylor Swift", "collectionName": "Midnights (3am Edition)", "collectionViewUrl": "https://music.apple.com/us/album/midnights-3am-edition/2?uo=4"},
          {"artistName": "Someone Else", "collectionName": "Midnights", "collectionViewUrl": "https://music.apple.com/us/album/midnights/9"},
          {"artistName": "Taylor Swift", "collectionName": "Midnights (The Til Dawn Edition)", "collectionViewUrl": "https://music.apple.com/us/album/midnights-til-dawn/3"},
          {"artistName": "Taylor Swift", "collectionName": "MIDNIGHTS", "collectionViewUrl": "https://music.apple.com/us/album/midnights/1"},
          {"artistName": "Taylor Swift", "collectionName": "Midnights", "collectionViewUrl": "https://music.apple.com/us/album/midnights/1?x=1"},
          {"artistName": "Taylor Swift", "collectionName": "Midnights (Deluxe)", "collectionViewUrl": "https://music.apple.com/us/album/midnights-deluxe/4"}
        ]}
        """.utf8)
        XCTAssertEqual(AppleMotion.pickAlbums(searchJSON: json, artist: "Taylor Swift", album: "Midnights"), [
            "https://music.apple.com/us/album/midnights/1",
            "https://music.apple.com/us/album/midnights-3am-edition/2",
            "https://music.apple.com/us/album/midnights-til-dawn/3",
        ])
        XCTAssertEqual(AppleMotion.pickAlbums(searchJSON: json, artist: "Taylor Swift", album: "Midnights", limit: 1).count, 1)
        XCTAssertTrue(AppleMotion.pickAlbums(searchJSON: json, artist: "Nobody", album: "Midnights").isEmpty)
    }

    func testLinksAreToldApart() {
        XCTAssertTrue(AppleMotion.isAlbumLink("https://music.apple.com/us/album/2093-p2/1820367485"))
        XCTAssertTrue(AppleMotion.isAlbumLink(" https://music.apple.com/gb/album/lyfestyle/1726442004?l=en "))
        XCTAssertFalse(AppleMotion.isAlbumLink("https://music.apple.com/us/artist/yeat/1460436838"))
        XCTAssertFalse(AppleMotion.isAlbumLink("https://evil.example/music.apple.com/us/album/x/1"))
        XCTAssertTrue(AppleMotion.isApple("https://mvod.itunes.apple.com/itunes-assets/x.m3u8"))
        XCTAssertTrue(AppleMotion.isApple("https://is1-ssl.mzstatic.com/a.png"))
        XCTAssertFalse(AppleMotion.isApple("https://apple.com.evil.example/x"))
        XCTAssertFalse(AppleMotion.isApple("http://mvod.itunes.apple.com/x"))
    }

    func testBothMotionCoversAreFoundInAPage() {
        let page = #"<script id="serialized-server-data">{"motionDetailSquare":{"previewFrame":{"url":"https://is1-ssl.mzstatic.com/a.jpg"},"video":"https:\/\/mvod.itunes.apple.com\/assets\/P1_default.m3u8"},"motionDetailTall":{"video":"https://mvod.itunes.apple.com/tall.m3u8"}}</script>"#
        XCTAssertEqual(AppleMotion.videoURL(inPage: page, kind: .square), "https://mvod.itunes.apple.com/assets/P1_default.m3u8")
        XCTAssertEqual(AppleMotion.videoURL(inPage: page, kind: .tall), "https://mvod.itunes.apple.com/tall.m3u8")
        XCTAssertNil(AppleMotion.videoURL(inPage: "<html>no video</html>", kind: .tall))
    }

    func testAMissingTallCoverIsNotMistakenForTheNextEntry() {
        let page = #"{"motionDetailTall":null,"motionDetailSquare":{"video":"https://mvod.itunes.apple.com/sq.m3u8"}}"#
        XCTAssertNil(AppleMotion.videoURL(inPage: page, kind: .tall))
        XCTAssertEqual(AppleMotion.videoURL(inPage: page, kind: .square), "https://mvod.itunes.apple.com/sq.m3u8")
        // An empty tall entry followed by a square one must not borrow the square's video.
        let empty = #"{"motionDetailTall":{"previewFrame":{}},"motionDetailSquare":{"video":"https://mvod.itunes.apple.com/sq.m3u8"}}"#
        XCTAssertNil(AppleMotion.videoURL(inPage: empty, kind: .tall))
    }

    private let master = "#EXTM3U\n#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=85959,CODECS=\"avc1.64001f\",RESOLUTION=486x486,URI=\"trick.m3u8\"\n"
        + "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=2170992,BANDWIDTH=2292715,CODECS=\"avc1.64001f\",FRAME-RATE=24.000,RESOLUTION=768x768\nhttps://mvod.itunes.apple.com/a/768.m3u8\n"
        + "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1568123,BANDWIDTH=1642836,CODECS=\"hvc1.2.20000000.L123.B0\",RESOLUTION=768x768\nhttps://mvod.itunes.apple.com/a/768h.m3u8\n"
        + "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=776050,CODECS=\"avc1.64001f\",RESOLUTION=486x486\n486a.m3u8\n"
        + "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1139283,CODECS=\"avc1.64001f\",RESOLUTION=486x486\n486b.m3u8\n"
        + "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=6674489,CODECS=\"avc1.640020\",RESOLUTION=1080x1080\nhttps://mvod.itunes.apple.com/a/1080.m3u8\n"

    func testTheSmallestBigEnoughH264FormIsChosen() {
        let offered = AppleMotion.variants(master: master, base: "https://mvod.itunes.apple.com/a/P1_default.m3u8")
        XCTAssertEqual(offered.count, 5, "the key-frame-only stream is no video to play")
        XCTAssertEqual(offered[3].url, "https://mvod.itunes.apple.com/a/486b.m3u8", "a relative address is made whole")
        XCTAssertEqual(offered[0].side, 768)
        XCTAssertEqual(offered[0].bandwidth, 2170992)
        XCTAssertFalse(offered[1].h264)
        // 720 wanted: the 768 H.264 one, never the HEVC one; 400: the better of the two 486s; 2000: the biggest there is.
        XCTAssertEqual(AppleMotion.choose(offered, side: 720)?.url, "https://mvod.itunes.apple.com/a/768.m3u8")
        XCTAssertEqual(AppleMotion.choose(offered, side: 400)?.url, "https://mvod.itunes.apple.com/a/486b.m3u8")
        XCTAssertEqual(AppleMotion.choose(offered, side: 2000)?.side, 1080)
        XCTAssertNil(AppleMotion.choose([], side: 400))
    }

    func testATallVideoIsMeasuredByItsShorterSide() {
        let tall = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=900000,CODECS=\"avc1.64001f\",RESOLUTION=810x1080\nt810.m3u8\n"
            + "#EXT-X-STREAM-INF:BANDWIDTH=2000000,CODECS=\"avc1.64001f\",RESOLUTION=1080x1440\nt1080.m3u8\n"
        let offered = AppleMotion.variants(master: tall, base: "https://mvod.itunes.apple.com/a/m.m3u8")
        XCTAssertEqual(offered.map { $0.side }, [810, 1080])
        XCTAssertEqual(AppleMotion.choose(offered, side: 800)?.url, "https://mvod.itunes.apple.com/a/t810.m3u8")
    }

    func testThePiecesOfAVideoAreListedInOrder() {
        let media = "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:6.0,\nseg0.m4s\n#EXTINF:6.0,\nseg1.m4s\n#EXT-X-ENDLIST\n"
        let pieces = AppleMotion.pieces(media: media, base: "https://mvod.itunes.apple.com/a/768.m3u8")
        XCTAssertEqual(pieces.opening, "https://mvod.itunes.apple.com/a/init.mp4")
        XCTAssertEqual(pieces.parts, ["https://mvod.itunes.apple.com/a/seg0.m4s", "https://mvod.itunes.apple.com/a/seg1.m4s"])
        XCTAssertEqual(AppleMotion.downloadList(pieces), [pieces.opening!] + pieces.parts)
        XCTAssertTrue(AppleMotion.isFragmentedMP4(pieces))
        XCTAssertFalse(AppleMotion.isEncrypted(media: media))
    }

    func testAVideoKeptAsOneFileIsFetchedOnce() {
        let media = "#EXTM3U\n#EXT-X-MAP:URI=\"all.mp4\",BYTERANGE=\"800@0\"\n#EXTINF:6.0,\n#EXT-X-BYTERANGE:5000@800\nall.mp4\n#EXTINF:6.0,\n#EXT-X-BYTERANGE:5000@5800\nall.mp4\n"
        let pieces = AppleMotion.pieces(media: media, base: "https://mvod.itunes.apple.com/a/768.m3u8")
        XCTAssertEqual(pieces.parts.count, 2)
        XCTAssertEqual(AppleMotion.downloadList(pieces), ["https://mvod.itunes.apple.com/a/all.mp4"])
    }

    func testTransportStreamAndEncryptedVideosAreRecognised() {
        let ts = AppleMotion.pieces(media: "#EXTM3U\n#EXTINF:6.0,\nseg0.ts\n", base: "https://mvod.itunes.apple.com/a/x.m3u8")
        XCTAssertFalse(AppleMotion.isFragmentedMP4(ts))
        XCTAssertTrue(AppleMotion.isEncrypted(media: "#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"k.bin\"\nseg.ts\n"))
        XCTAssertFalse(AppleMotion.isEncrypted(media: "#EXTM3U\n#EXT-X-KEY:METHOD=NONE\nseg.ts\n"))
    }

    func testAttributesKeepQuotedCommas() {
        let attrs = AppleMotion.attributes("BANDWIDTH=10,CODECS=\"avc1.64001f,mp4a.40.2\",RESOLUTION=2x2")
        XCTAssertEqual(attrs["BANDWIDTH"], "10")
        XCTAssertEqual(attrs["CODECS"], "avc1.64001f,mp4a.40.2")
        XCTAssertEqual(attrs["RESOLUTION"], "2x2")
    }
}
