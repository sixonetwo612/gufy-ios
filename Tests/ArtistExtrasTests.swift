import XCTest
@testable import GufyPlayer

// The pure parts of the artist page extras: Deezer's and the server's answers, and the "Fans also like" cards.
final class ArtistExtrasTests: XCTestCase {
    private let searchJSON = """
    {"data":[
      {"id":1,"name":"Aurora Vale Tribute","nb_fan":10,"link":"https://www.deezer.com/artist/1","picture_medium":"https://cdn-images.dzcdn.net/images/artist/a/250x250.jpg"},
      {"id":2,"name":"AURORA vale","nb_fan":123456,"link":"https://www.deezer.com/artist/2","picture_medium":"https://cdn-images.dzcdn.net/images/artist/b/250x250.jpg"}
    ],"total":2}
    """

    func testBestMatchTakesTheExactNameIgnoringCase() {
        let found = ArtistExtras.bestMatch(searchJSON: Data(searchJSON.utf8), name: "Aurora Vale")
        XCTAssertEqual(found?.id, 2)
        XCTAssertEqual(found?.fans, 123456)
    }

    func testBestMatchIgnoresAccents() {
        let json = #"{"data":[{"id":7,"name":"Beyoncé","nb_fan":5}]}"#
        XCTAssertEqual(ArtistExtras.bestMatch(searchJSON: Data(json.utf8), name: "beyonce")?.id, 7)
    }

    func testBestMatchNilWhenNoNameMatchesOrJSONIsBad() {
        XCTAssertNil(ArtistExtras.bestMatch(searchJSON: Data(searchJSON.utf8), name: "Someone Else"))
        XCTAssertNil(ArtistExtras.bestMatch(searchJSON: Data("nope".utf8), name: "Aurora Vale"))
        XCTAssertNil(ArtistExtras.bestMatch(searchJSON: Data(#"{"data":[]}"#.utf8), name: "Aurora Vale"))
    }

    func testPictureFromAnotherHostIsDropped() {
        let json = #"{"data":[{"id":3,"name":"X","nb_fan":1,"picture_medium":"https://evil.example.com/p.jpg","link":"https://evil.example.com/x"}]}"#
        let found = ArtistExtras.bestMatch(searchJSON: Data(json.utf8), name: "X")
        XCTAssertNil(found?.picture)
        XCTAssertEqual(found?.link, "")
        XCTAssertEqual(found.flatMap(ArtistExtras.pageURL)?.absoluteString, "https://www.deezer.com/artist/3")
    }

    func testRelatedKeepsOrderAndLimit() {
        let json = #"{"data":[{"id":1,"name":"A","nb_fan":1},{"id":2,"name":"B","nb_fan":2},{"id":3,"name":"C"},{"name":"no id"}]}"#
        let list = ArtistExtras.related(json: Data(json.utf8), limit: 2)
        XCTAssertEqual(list.map { $0.name }, ["A", "B"])
        let all = ArtistExtras.related(json: Data(json.utf8))
        XCTAssertEqual(all.map { $0.name }, ["A", "B", "C"])
        XCTAssertEqual(all[2].fans, 0)
    }

    func testServerArtistsReadsObjectOrList() {
        let object = #"{"artists":[{"name":"Mika","listeners":3},{"name":"Zed"},{"listeners":2}]}"#
        XCTAssertEqual(ArtistExtras.serverArtists(from: Data(object.utf8)),
                       [ServerArtist(name: "Mika", listeners: 3), ServerArtist(name: "Zed", listeners: 0)])
        let list = #"[{"name":"Mika","listeners":1}]"#
        XCTAssertEqual(ArtistExtras.serverArtists(from: Data(list.utf8)), [ServerArtist(name: "Mika", listeners: 1)])
        XCTAssertEqual(ArtistExtras.serverArtists(from: Data("x".utf8)), [])
    }

    func testFreshnessIsSevenDays() {
        let week = 7.0 * 24 * 3600
        XCTAssertTrue(ArtistExtras.isFresh(savedAt: 1000, now: 1000 + week - 1))
        XCTAssertFalse(ArtistExtras.isFresh(savedAt: 1000, now: 1000 + week))
        XCTAssertFalse(ArtistExtras.isFresh(savedAt: 1000, now: 999))
    }

    func testPictureAndPageHosts() {
        XCTAssertTrue(ArtistExtras.isDeezerPicture("https://cdn-images.dzcdn.net/a.jpg"))
        XCTAssertFalse(ArtistExtras.isDeezerPicture("http://cdn-images.dzcdn.net/a.jpg"))
        XCTAssertFalse(ArtistExtras.isDeezerPicture("https://dzcdn.net.evil.com/a.jpg"))
        XCTAssertTrue(ArtistExtras.isDeezerPage("https://www.deezer.com/artist/2"))
        XCTAssertFalse(ArtistExtras.isDeezerPage("https://deezer.com.evil.com/artist/2"))
    }

    func testPictureBytesCheck() {
        XCTAssertTrue(ArtistExtras.looksLikePicture(Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6])))
        XCTAssertTrue(ArtistExtras.looksLikePicture(Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5, 6])))
        XCTAssertFalse(ArtistExtras.looksLikePicture(Data("<html>not a picture</html>".utf8)))
        XCTAssertFalse(ArtistExtras.looksLikePicture(Data()))
    }

    func testCardsServerFirstNoDuplicatesNotSelf() {
        let server = [ServerArtist(name: "Mika Sorensen", listeners: 3),
                      ServerArtist(name: "aurora VALE", listeners: 9),      // the artist itself
                      ServerArtist(name: "Neon Parade", listeners: 1)]
        let deezer = [DeezerArtist(id: 1, name: "neon parade", fans: 5, link: "", picture: nil),   // already there
                      DeezerArtist(id: 2, name: "Glass Harbor", fans: 48_000, link: "", picture: nil),
                      DeezerArtist(id: 3, name: "Dune Static", fans: 1_500, link: "", picture: nil)]
        let cards = ArtistExtras.cards(server: server, deezer: deezer, selfName: "Aurora Vale",
                                        libraryKeys: ["mika sorensen", "dune static"])
        XCTAssertEqual(cards.map { $0.name }, ["Mika Sorensen", "Neon Parade", "Glass Harbor", "Dune Static"])
        XCTAssertEqual(cards.map { $0.inLibrary }, [true, false, false, true])
        XCTAssertEqual(cards[0].under, "3 listeners on your server")
        XCTAssertEqual(cards[1].under, "1 listener on your server")
        XCTAssertEqual(cards[2].under, "48K fans on Deezer")
        XCTAssertEqual(cards[3].under, "In your library")
        XCTAssertEqual(cards[2].link?.absoluteString, "https://www.deezer.com/artist/2")
    }

    func testCardsStopAtTheLimit() {
        let deezer = (1...30).map { DeezerArtist(id: $0, name: "Artist \($0)", fans: 1, link: "", picture: nil) }
        let cards = ArtistExtras.cards(server: [], deezer: deezer, selfName: "Nobody", libraryKeys: [])
        XCTAssertEqual(cards.count, 16)
        XCTAssertEqual(cards.first?.name, "Artist 1")
    }

    func testFakeHotSongMatchesTheFakeLibrary() {
        let library = FakeLibrary.make().tracks
        let found = FireMatch.matches(ArtistExtrasFake.hot, library: library)
        XCTAssertEqual(found.keys.sorted(), ["1001"])
    }
}
