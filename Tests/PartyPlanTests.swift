import XCTest
@testable import GufyPlayer

// Batch 5b contract: the party queue rules (PartyPlan), party links, the wire shapes and the library list.
final class PartyPlanTests: XCTestCase {
    private func item(_ id: Int, key: String? = nil, votes: Int = 0) -> PartyItem {
        PartyItem(id: id, key: key ?? "k\(id)", title: "T\(id)", artist: "A", album: "", durationMs: nil, by: "ada",
                  atMs: Int64(id), votes: votes, voted: false, mine: false)
    }

    // MARK: changes

    func testNewOpenSongsTheHostHasGoInInPartyOrder() {
        let open = [item(5), item(2), item(9, key: "missing"), item(7)]
        let changes = PartyPlan.changes(open: open, placed: [2: 100], playingPlace: 50, has: { $0 != "missing" })
        XCTAssertEqual(changes.add.map(\.id), [5, 7], "already placed (2) and not on the phone (9) are left out; order kept")
        XCTAssertEqual(changes.drop, [])
    }

    func testSongsNoLongerOpenComeOutButNeverThePlayingOne() {
        let changes = PartyPlan.changes(open: [item(3)], placed: [1: 100, 2: 101, 3: 102], playingPlace: 101, has: { _ in true })
        XCTAssertEqual(changes.drop, [1], "2 is playing (just marked played), so it stays")
        XCTAssertTrue(changes.add.isEmpty)
    }

    func testNothingChangedMeansNoChanges() {
        let open = [item(1), item(2)]
        let changes = PartyPlan.changes(open: open, placed: [1: 10, 2: 11], playingPlace: 9, has: { _ in true })
        XCTAssertTrue(changes.isEmpty)
        XCTAssertNil(PartyPlan.upcomingOrder(upcoming: [10, 11, 12], partyPlaces: [10, 11]))
    }

    func testDropsAreSortedSoTheResultIsStable() {
        let changes = PartyPlan.changes(open: [], placed: [9: 1, 3: 2, 7: 3], playingPlace: nil, has: { _ in true })
        XCTAssertEqual(changes.drop, [3, 7, 9])
    }

    // MARK: upcomingOrder

    func testPartySongsGoFirstInPartyOrderThenTheHostsOwnAsTheyWere() {
        XCTAssertEqual(PartyPlan.upcomingOrder(upcoming: [10, 11, 12, 13], partyPlaces: [13, 11]), [3, 1, 0, 2])
    }

    func testVotesChangingSwapsOnlyThePartySongs() {
        // Party songs 20 and 21 already first; the votes now put 21 ahead.
        XCTAssertEqual(PartyPlan.upcomingOrder(upcoming: [20, 21, 30, 31], partyPlaces: [21, 20]), [1, 0, 2, 3])
    }

    func testPlacesNotUpcomingAndRepeatsAreIgnored() {
        // 99 is not in next up (played, or the playing song); 13 is listed twice.
        XCTAssertEqual(PartyPlan.upcomingOrder(upcoming: [10, 11, 12, 13], partyPlaces: [99, 13, 13]), [3, 0, 1, 2])
        XCTAssertNil(PartyPlan.upcomingOrder(upcoming: [], partyPlaces: [1]))
    }

    func testTheResultIsAlwaysAPermutation() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let upcoming = Array(0..<Int.random(in: 0...12, using: &generator)).map { $0 * 3 + 100 }
            let party = upcoming.shuffled(using: &generator).prefix(Int.random(in: 0...upcoming.count, using: &generator))
            guard let order = PartyPlan.upcomingOrder(upcoming: upcoming, partyPlaces: Array(party) + [7]) else { continue }
            XCTAssertEqual(order.sorted(), Array(upcoming.indices))
            // Party songs first, in party order; the rest keep their order.
            let placed = order.map { upcoming[$0] }
            XCTAssertEqual(Array(placed.prefix(party.count)), Array(party))
            let rest = placed.dropFirst(party.count)
            XCTAssertEqual(Array(rest), upcoming.filter { !party.contains($0) })
        }
    }

    // MARK: playing

    func testThePlayingPlaceFindsItsPartySong() {
        XCTAssertEqual(PartyPlan.playing(playingPlace: 101, placed: [1: 100, 2: 101]), 2)
        XCTAssertNil(PartyPlan.playing(playingPlace: 102, placed: [1: 100]))
        XCTAssertNil(PartyPlan.playing(playingPlace: nil, placed: [1: 100]))
    }

    // MARK: links

    func testCodesAreReadInAnyCaseAndBadOnesRefused() {
        XCTAssertEqual(PartyLink.code(" abc234 "), "ABC234")
        XCTAssertNil(PartyLink.code("ABC10O"))
        XCTAssertNil(PartyLink.code("ABC23"))
        XCTAssertNil(PartyLink.code("ABC2345"))
    }

    func testPartyLinksAreRead() {
        XCTAssertEqual(PartyLink.code(from: URL(string: "gufy://party/abc234")!), "ABC234")
        XCTAssertEqual(PartyLink.code(from: URL(string: "https://gufy.example.com/party/ABC234")!), "ABC234")
        XCTAssertEqual(PartyLink.code(from: URL(string: "https://gufy.example.com/party/ABC234/")!), "ABC234")
        XCTAssertNil(PartyLink.code(from: URL(string: "gufy://album?title=x")!))
        XCTAssertNil(PartyLink.code(from: URL(string: "https://gufy.example.com/join/ABC234")!))
        XCTAssertNil(PartyLink.code(from: URL(string: "gufy://party/ABC234/extra")!))
        XCTAssertNil(PartyLink.code(from: URL(string: "ftp://x/party/ABC234")!))
    }

    func testThePageAddressIsTheServerPlusPartyAndCode() {
        XCTAssertEqual(PartyLink.page(base: URL(string: "https://gufy.example.com")!, code: "ABC234").absoluteString,
                       "https://gufy.example.com/party/ABC234")
        XCTAssertEqual(PartyLink.page(base: URL(string: "https://gufy.example.com/")!, code: "ABC234").absoluteString,
                       "https://gufy.example.com/party/ABC234")
        XCTAssertEqual(PartyLink.appLink(code: "ABC234").absoluteString, "gufy://party/ABC234")
    }

    // MARK: wire

    func testAPartyViewDecodesFromTheServersShape() throws {
        let json = """
        {"code":"ABC234","host_name":"vin","on":true,"per_guest":3,
         "song":{"title":"Talk","artist":"Yeat","album":"2 Alive","duration_ms":150000},
         "position_ms":42000,"playing":true,"at_ms":1000,"server_ms":1500,
         "items":[{"id":4,"key":"123","title":"Up","artist":"B","album":"","duration_ms":null,"by":"ada","at_ms":900,
                   "votes":2,"voted":true,"mine":false}],
         "guests":["ada"],"me":{"name":"ada","guest":true,"host":false,"open":1,"left":2}}
        """
        let view = try JSONDecoder().decode(PartyView.self, from: Data(json.utf8))
        XCTAssertEqual(view.hostName, "vin")
        XCTAssertEqual(view.song?.durationMs, 150000)
        XCTAssertEqual(view.items.first?.key, "123")
        XCTAssertEqual(view.items.first?.votes, 2)
        XCTAssertEqual(view.me.left, 2)
        let host = try JSONDecoder().decode(PartyMe.self, from: Data(#"{"name":"vin","guest":false,"host":true,"open":0,"left":null}"#.utf8))
        XCTAssertNil(host.left)
    }

    func testALibrarySongEncodesSnakeCase() throws {
        let song = LibrarySongWire(key: "1", file: "/m/a.flac", title: "A", artist: "B", album: "C", durationMs: 1000)
        let text = String(decoding: try JSONEncoder().encode(song), as: UTF8.self)
        XCTAssertTrue(text.contains(#""duration_ms":1000"#), text)
    }

    // MARK: library list

    func testTheLibraryListKeepsGoodSongsAndCutsLongText() {
        let tracks = [
            Track(key: "1", title: "Song", artist: "Album Artist", trackArtist: "Feat Artist", album: "Al", durationMs: 1000, file: "/m/1.flac"),
            Track(key: "2", title: "  ", artist: "X"),                                    // no title: left out
            Track(key: "", title: "No key"),                                             // no key: left out
            Track(key: "3", title: String(repeating: "t", count: 250), artist: "Y", durationMs: 30_000_000),
        ]
        let entries = LibraryCatalog.entries(from: tracks)
        XCTAssertEqual(entries.map(\.key), ["1", "3"])
        XCTAssertEqual(entries[0].artist, "Feat Artist", "the song's own artist wins")
        XCTAssertEqual(entries[0].file, "/m/1.flac")
        XCTAssertEqual(entries[1].title.count, 200)
        XCTAssertNil(entries[1].durationMs, "over 6 hours is dropped")
        XCTAssertEqual(entries[1].file, "")
    }

    func testTheFingerprintIgnoresOrderButNotContent() {
        let a = LibrarySongWire(key: "1", title: "A")
        let b = LibrarySongWire(key: "2", title: "B")
        XCTAssertEqual(LibraryCatalog.fingerprint([a, b]), LibraryCatalog.fingerprint([b, a]))
        XCTAssertNotEqual(LibraryCatalog.fingerprint([a, b]), LibraryCatalog.fingerprint([a]))
        XCTAssertNotEqual(LibraryCatalog.fingerprint([a]), LibraryCatalog.fingerprint([LibrarySongWire(key: "1", title: "A2")]))
        XCTAssertEqual(LibraryCatalog.fingerprint([]).count, 64)
    }
}
