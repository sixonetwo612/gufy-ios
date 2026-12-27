import XCTest
@testable import GufyPlayer

// Release radar: the pure rules, and the client with a made-up network and a fake clock. All names are made up.
final class ReleaseRadarTests: XCTestCase {
    private var folder: URL!
    private let clock = GufyTestClock()          // starts 15 Jan 2027
    private let slept = Slept()

    final class Slept: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Double] = []
        var all: [Double] { lock.lock(); defer { lock.unlock() }; return list }
        func add(_ value: Double) { lock.lock(); list.append(value); lock.unlock() }
    }

    private let today = ReleaseRadar.dayNumber(year: 2027, month: 1, day: 15)
    private let vale = RadarArtist(key: "auroravale", name: "Aurora Vale")
    private let harbor = RadarArtist(key: "glassharbor", name: "Glass Harbor")

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("radar-test-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func make() -> ReleaseRadarClient {
        let clock = self.clock, slept = self.slept
        return ReleaseRadarClient(session: StubURLProtocol.session(), folder: folder, now: { clock.date },
                                  sleep: { seconds in
                                      slept.add(seconds)
                                      clock.date = clock.date.addingTimeInterval(seconds)
                                  })
    }

    private static let releasesJSON = #"""
    {"release-groups":[
     {"id":"r-new","title":"Harvest Line","primary-type":"Album","first-release-date":"2027-01-10","secondary-types":[]},
     {"id":"r-live","title":"On Stage","primary-type":"Album","first-release-date":"2027-01-11","secondary-types":["Live"]},
     {"id":"r-old","title":"Long Ago","primary-type":"Album","first-release-date":"2019-05-01"},
     {"id":"r-other","title":"Talk","primary-type":"Other","first-release-date":"2027-01-01"},
     {"id":"r-next","title":"Spring Signal","primary-type":"Single","first-release-date":"2027-03-02"},
     {"title":"No id","primary-type":"EP","first-release-date":"2027-01-01"}
    ]}
    """#

    private func answer(_ request: URLRequest) -> (Int, String) {
        let url = request.url!.absoluteString
        if url.contains("/ws/2/artist?") {
            if url.contains("Aurora") { return (200, #"{"artists":[{"id":"a-1","name":"Aurora Vale","score":100}]}"#) }
            return (200, #"{"artists":[{"id":"a-2","name":"Glass Harbour Band","score":100}]}"#)
        }
        return (200, Self.releasesJSON)
    }

    // MARK: pure

    func testNamesAndTitles() {
        XCTAssertEqual(ReleaseRadar.plainName("Auróra  Vale!"), "auroravale")
        XCTAssertEqual(ReleaseRadar.titleKey("Harvest Line (Deluxe Edition)"), "harvest line")
        XCTAssertEqual(ReleaseRadar.titleKey("Hârvest Line - EP"), "harvest line")
        XCTAssertEqual(ReleaseRadar.titleKey("Harvest Line [Remix]"), "harvest line remix")
        XCTAssertEqual(ReleaseRadar.leadName("Auróra Vale feat. Someone"), "Auróra Vale")
        XCTAssertEqual(ReleaseRadar.artistQuery("The \"Quiet\"  Ones"), "artist:\"The Quiet Ones\"")
    }

    func testArtistMatchNeedsTheNameAndAHighScore() {
        func id(_ json: String) -> String? {
            ReleaseRadar.artistID(ReleaseRadar.rows(Data(json.utf8), "artists") ?? [], name: "Aurora Vale")
        }
        XCTAssertEqual(id(#"{"artists":[{"id":"x","name":"AURÓRA VALE","score":95}]}"#), "x")
        XCTAssertNil(id(#"{"artists":[{"id":"x","name":"Aurora Vale","score":80}]}"#))
        XCTAssertNil(id(#"{"artists":[{"id":"x","name":"Aurora Valley","score":100}]}"#))
        XCTAssertNil(ReleaseRadar.rows(Data("<html>".utf8), "artists"))
        XCTAssertNil(ReleaseRadar.rows(Data(#"{"error":"x"}"#.utf8), "artists"))
    }

    func testDates() {
        XCTAssertEqual(ReleaseRadar.dayNumber(year: 1970, month: 1, day: 1), 0)
        XCTAssertEqual(today, 20_833)
        XCTAssertTrue(ReleaseRadar.isRecent("2026-10-17", today: today))     // 90 days ago
        XCTAssertFalse(ReleaseRadar.isRecent("2026-10-16", today: today))
        XCTAssertTrue(ReleaseRadar.isRecent("2026", today: today))           // counts by 31 Dec
        XCTAssertFalse(ReleaseRadar.isRecent("2026-09", today: today))
        XCTAssertFalse(ReleaseRadar.isRecent("2027-02-30", today: today))
        XCTAssertFalse(ReleaseRadar.isRecent("", today: today))
        XCTAssertEqual(ReleaseRadar.when("2027-02-12", today: today), "Out 12 Feb")
        XCTAssertEqual(ReleaseRadar.when("2027-01-15", today: today), "Today")
        XCTAssertEqual(ReleaseRadar.when("2027-01-14", today: today), "1 day ago")
        XCTAssertEqual(ReleaseRadar.when("2027-01-12", today: today), "3 days ago")
        XCTAssertEqual(ReleaseRadar.when("2027-03", today: today), "Out in Mar 2027")
        XCTAssertEqual(ReleaseRadar.when("2026-11", today: today), "Nov 2026")
        XCTAssertEqual(ReleaseRadar.when("2027", today: today), "2027")
    }

    func testCardsAreFilteredAndOrdered() {
        func release(_ id: String, _ title: String, _ date: String) -> RadarRelease {
            RadarRelease(id: id, title: title, kind: "Album", date: date)
        }
        var state = RadarState()
        state.fetched[vale.key] = .init(at: 0, releases: [
            release("a", "Older", "2026-12-01"), release("b", "Far Ahead", "2027-04-01"),
            release("c", "Owned", "2027-01-01"), release("d", "Soon", "2027-01-20"),
            release("e", "Newer", "2027-01-10"), release("e", "Newer", "2027-01-10")
        ])
        let owned: Set<String> = [ReleaseRadar.ownedKey(artist: vale.key, title: "owned (Deluxe)")]
        let cards = ReleaseRadar.cards(artists: [vale], state: state, owned: owned, today: today)
        XCTAssertEqual(cards.map { $0.title }, ["Soon", "Far Ahead", "Newer", "Older"])

        state.fetched[vale.key] = .init(at: 0, releases: (0..<40).map { release("n\($0)", "T\($0)", "2027-01-01") })
        XCTAssertEqual(ReleaseRadar.cards(artists: [vale], state: state, owned: [], today: today).count, 30)
    }

    func testWatchedSkipsNeverSuggestAndVariousArtists() {
        let tracks = [
            Track(key: "1", title: "One", artist: "Aurora Vale", viewCount: 5),
            Track(key: "2", title: "Two", artist: "Glass Harbor", viewCount: 9),
            Track(key: "3", title: "Three", artist: "Various Artists", viewCount: 50),
            Track(key: "4", title: "Four", artist: "Quiet Ones", viewCount: 30),
            Track(key: "5", title: "Five", artist: "Unplayed Band"),
            Track(key: "6", title: "Six", artist: "", viewCount: 3)
        ]
        var suggest = SuggestLess()
        suggest.set(key: SuggestLess.key(for: tracks[3]), title: "Four", artist: "Quiet Ones", level: .never, added: 1)
        let found = ReleaseRadar.watched(tracks: tracks, usage: [:], likes: [:], suggest: suggest)
        XCTAssertEqual(found.map { $0.name }, ["Glass Harbor", "Aurora Vale"])
    }

    func testNextStep() {
        let now = 1_800_000_000.0
        var state = RadarState()
        func next(skipped: Set<String> = []) -> RadarStep? {
            ReleaseRadar.nextStep(artists: [vale, harbor], state: state, now: now, skipped: skipped)
        }
        XCTAssertEqual(next(), .findArtist(vale))
        XCTAssertEqual(next(skipped: [vale.key]), .findArtist(harbor))
        state.ids[vale.key] = .init(id: "a-1", at: now)
        XCTAssertEqual(next(), .releases(vale, id: "a-1"))
        state.fetched[vale.key] = .init(at: now - 100, releases: [])
        state.ids[harbor.key] = .init(id: nil, at: now - 29 * 86_400)
        XCTAssertNil(next())                                          // "no match" is remembered
        state.ids[harbor.key] = .init(id: nil, at: now - 31 * 86_400)
        XCTAssertEqual(next(), .findArtist(harbor))                   // for 30 days
        state.blockedUntil = now + 10
        XCTAssertNil(next())
        state.blockedUntil = nil
        state.roundDoneAt = now - 3_600
        XCTAssertNil(next())                                          // one round a day
    }

    // MARK: client

    func testRoundAsksOncePerSecondAndOnlyNames() async {
        StubURLProtocol.reset { self.answer($0) }
        let client = make()
        await client.round(artists: [vale, harbor])
        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.count, 3)        // two look-ups, one list (no match for the second)
        XCTAssertEqual(slept.all.count, 2)
        XCTAssertTrue(slept.all.allSatisfy { $0 >= 1 })
        XCTAssertTrue(requests.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent") == "Gufy/1.0" })
        XCTAssertTrue(requests.allSatisfy { $0.url?.scheme == "https" && $0.url?.host == "musicbrainz.org" })
        let state = await client.current()
        XCTAssertEqual(state.fetched[vale.key]?.releases.map { $0.id }, ["r-new", "r-next"])
        XCTAssertNil(state.ids[harbor.key]?.id)
        XCTAssertNotNil(state.roundDoneAt)

        // Not again the same day, also after a restart; again a day later.
        await make().round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 3)
        clock.date = clock.date.addingTimeInterval(86_400 + 60)
        await make().round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 4)     // only Vale's list: both ids are kept
    }

    func testBusyStopsForAnHourAndTheRoundResumes() async {
        StubURLProtocol.reset { request in
            request.url!.absoluteString.contains("Glass") ? (503, "") : self.answer(request)
        }
        let client = make()
        await client.round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 3)
        clock.date = clock.date.addingTimeInterval(3_500)
        await client.round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 3)     // still waiting

        StubURLProtocol.reset { self.answer($0) }
        clock.date = clock.date.addingTimeInterval(200)
        await make().round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 1)     // what was fetched before counts
        let state = await make().current()
        XCTAssertNotNil(state.roundDoneAt)
    }

    func testBrokenAnswerIsNotRemembered() async {
        StubURLProtocol.reset { _ in (200, "not json") }
        let client = make()
        await client.round(artists: [vale, harbor])
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
        let state = await client.current()
        XCTAssertTrue(state.ids.isEmpty)
        XCTAssertTrue(state.fetched.isEmpty)
    }
}
