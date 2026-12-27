import XCTest
@testable import GufyPlayer

// Samples and credits: reading MusicBrainz's answers (after the desktop's samples.rs tests), matching the
// library and what is kept. Everything here is made up; no test touches the network.
final class SongLinksTests: XCTestCase {
    private func json(_ text: String) -> [String: Any] {
        SongLinkRules.object(Data(text.utf8)) ?? [:]
    }

    func testARecordingsLinksAreReadByTheirDirection() {
        let read = SongLinkRules.readRecording(json(#"""
        {"relations":[
         {"type":"samples material","direction":"forward","target-type":"recording","recording":{"id":"f1a6","title":"Old Tune","artist-credit":[{"name":"The Inventions","joinphrase":""}]}},
         {"type":"samples material","direction":"backward","target-type":"recording","recording":{"id":"7703","title":"New Mouth","artist-credit":[{"name":"Nobody Real","joinphrase":""}]}},
         {"type":"mashes up","direction":"backward","target-type":"recording","recording":{"id":"1df6","title":"Two Tunes"}},
         {"type":"edit","direction":"forward","target-type":"recording","recording":{"id":"040c","title":"Old Tune"}},
         {"type":"performance","direction":"forward","target-type":"work","work":{"id":"972c","title":"Old Tune"}}
        ]}
        """#))
        XCTAssertEqual(read.samples.map { "\($0.title)/\($0.artist)" }, ["Old Tune/The Inventions"])
        XCTAssertEqual(read.sampledBy.map { $0.title }, ["New Mouth", "Two Tunes"])
        XCTAssertEqual(read.workID, "972c")
        XCTAssertFalse(read.isCover)
    }

    func testMissingAndNullFieldsAreSkipped() {
        let read = SongLinkRules.readRecording(json(#"""
        {"artist-credit":null,"relations":[null,{},
         {"type":"samples material","target-type":"recording","recording":null},
         {"type":"samples material","target-type":"recording","recording":{"id":"bad/id","title":"T"}},
         {"type":"samples material","target-type":"recording","recording":{"id":"a1","title":null}},
         {"type":"producer","artist":null},
         {"type":"performance","target-type":"work","work":{"id":null,"relations":null},"attributes":null}
        ]}
        """#))
        XCTAssertEqual(read, RecordingRead())
        XCTAssertEqual(SongLinkRules.readRecording([:]), RecordingRead())
        XCTAssertNil(SongLinkRules.candidates(Data("{}".utf8), title: "T", artist: "A"))
    }

    func testCoversComeFromTheWorkEachArtistOnceAndNeverTheSongsOwn() {
        let relations = json(#"""
        {"relations":[
         {"type":"performance","attributes":["cover"],"recording":{"id":"a"}},
         {"type":"performance","attributes":["cover","live"],"recording":{"id":"b"}},
         {"type":"performance","attributes":[],"recording":{"id":"c"}},
         {"type":"performance","attributes":["live"],"recording":{"id":"d"}},
         {"type":"performance","attributes":["cover"],"recording":{"id":"e"}}
        ]}
        """#)
        let listed = ReleaseRadar.rows(Data(#"""
        {"recordings":[
         {"id":"a","title":"Lamp","first-release-date":"2010-05-18","artist-credit":[{"name":"Lullaby Players"}]},
         {"id":"b","title":"Lamp (live)","first-release-date":"2009","artist-credit":[{"name":"Some Band"}]},
         {"id":"c","title":"Lamp","first-release-date":"2007-08-13","artist-credit":[{"name":"Ada Invented"}]},
         {"id":"d","title":"Lamp (live)","first-release-date":"2008","artist-credit":[{"name":"Ada Invented"}]},
         {"id":"e","title":"Lamp","first-release-date":"2012","artist-credit":[{"name":"Lullaby Players"}]}
        ]}
        """#.utf8), "recordings") ?? []
        let plain = SongLinkRules.readWork(relations: relations, listed: listed, artist: "Ada Invented", isCover: false)
        XCTAssertTrue(plain.original.isEmpty)
        XCTAssertEqual(plain.covers.map { $0.id }, ["b", "a"])
        XCTAssertEqual(plain.covers.map { $0.year }, [2009, 2010])
        let cover = SongLinkRules.readWork(relations: relations, listed: listed, artist: "Lullaby Players", isCover: true)
        XCTAssertEqual(cover.original.map { $0.artist }, ["Ada Invented"])
    }

    func testOtherVersionsAreLookedUpLast() {
        XCTAssertTrue(SongLinkRules.otherVersion("live, 2011-04-17: Somewhere"))
        XCTAssertTrue(SongLinkRules.otherVersion("part of a DJ-mix"))
        XCTAssertFalse(SongLinkRules.otherVersion("radio edit"))
        XCTAssertFalse(SongLinkRules.otherVersion("clean"))
        XCTAssertFalse(SongLinkRules.otherVersion(""))
        let data = Data(#"""
        {"recordings":[
         {"id":"live","title":"Lamp","disambiguation":"live","first-release-date":"1990","artist-credit":[{"name":"Ada"}]},
         {"id":"late","title":"Lamp","first-release-date":"2005","artist-credit":[{"name":"Ada"}]},
         {"id":"other","title":"Lamp","artist-credit":[{"name":"Someone Else"}]},
         {"id":"early","title":"Lamp","releases":[{"date":"2001-02-03"}],"artist-credit":[{"name":"Ada"}]},
         {"id":"undated","title":"Lamp","disambiguation":null,"artist-credit":[{"name":"Ada"}]}
        ]}
        """#.utf8)
        XCTAssertEqual(SongLinkRules.candidates(data, title: "Lamp", artist: "Ada"), ["early", "late", "undated"])
        XCTAssertEqual(SongLinkRules.searchQuery(title: "A \"B\"", artist: "Ada; Bo"), "recording:\"A B\" AND artist:\"Ada\"")
    }

    func testCreditsAreGroupedByRoleEachNameOnce() {
        let first = SongLinkRules.readRecording(json(#"""
        {"artist-credit":[{"name":"Ada","joinphrase":" feat. "},{"name":"Bo","joinphrase":""}],
         "relations":[
          {"type":"mix","artist":{"name":"Mia"}},{"type":"producer","artist":{"name":"Pat"}},
          {"type":"producer","artist":{"name":"Pat"}},{"type":"cover art","artist":{"name":"Nobody"}},
          {"type":"vocal","attributes":["guest"],"artist":{"name":"Gil"}},{"type":"vocal","artist":{"name":"Ada"}},
          {"type":"performance","target-type":"work","work":{"id":"w1","relations":[
            {"type":"composer","artist":{"name":"Noa"}},{"type":"lyricist","artist":{"name":"Noa"}}]}}]}
        """#))
        XCTAssertEqual(first.credits, [CreditGroup(role: "Producers", names: ["Pat"]),
                                       CreditGroup(role: "Writers", names: ["Noa"]),
                                       CreditGroup(role: "Lyricists", names: ["Noa"]),
                                       CreditGroup(role: "Mixing", names: ["Mia"]),
                                       CreditGroup(role: "Featured", names: ["Gil", "Bo"])])
        let both = SongLinkRules.merged(first.credits, [CreditGroup(role: "Engineers", names: ["Eve"]),
                                                        CreditGroup(role: "Producers", names: ["Pat", "Quin"])])
        XCTAssertEqual(both.map { $0.role }, ["Producers", "Writers", "Lyricists", "Mixing", "Engineers", "Featured"])
        XCTAssertEqual(both.first?.names, ["Pat", "Quin"])
    }

    func testNothingFoundIsAskedAgainAfterThirtyDays() {
        let empty = SongLinks(looked: 1_000)
        XCTAssertTrue(empty.isFresh(now: 1_000 + 29 * 86_400))
        XCTAssertFalse(empty.isFresh(now: 1_000 + 30 * 86_400))
        var found = empty
        found.credits = [CreditGroup(role: "Producers", names: ["Pat"])]
        XCTAssertFalse(found.isFresh(now: 1_000 + 30 * 86_400))    // credits alone: samples may come later
        found.samples = [LinkedSong(id: "a-1", title: "Old Song", artist: "Quin")]
        XCTAssertTrue(found.isFresh(now: 1_000 + 900 * 86_400))
    }

    func testLinkedSongsAreFoundInTheLibrary() {
        func track(_ key: String, _ title: String, _ artist: String) -> Track {
            Track(key: key, title: title, artist: artist, trackArtist: "", album: "", albumKey: "", number: nil,
                  disc: nil, durationMs: nil, part: "", container: "", codec: "", bitrate: nil, bitDepth: nil,
                  samplingRate: nil, thumb: nil, year: nil, addedAt: 0, genre: "", viewCount: nil,
                  userRating: nil, file: nil)
        }
        let linked = [LinkedSong(id: "1", title: "Lámp", artist: "Ada feat. Bo"),
                      LinkedSong(id: "2", title: "Lamp", artist: "Someone Else"),
                      LinkedSong(id: "3", title: "Lamp", artist: "Ada", release: true)]
        let placed = SongLinkRules.inLibrary(linked, tracks: [track("k", "Lamp", "Ada")])
        XCTAssertEqual(placed.mapValues { $0.key }, ["1": "k"])
    }

    // MARK: the client

    // Hands out one prepared answer per request, by path; counts what was asked.
    private actor FakeMusicBrainz {
        var answers: [String: MusicBrainzClient.Answer]
        private(set) var asked: [String] = []
        init(_ answers: [String: MusicBrainzClient.Answer]) { self.answers = answers }
        func get(_ path: String, _ query: [(String, String)]) -> MusicBrainzClient.Answer {
            let key = query.contains(where: { $0.0 == "work" }) ? "covers" : path
            asked.append(key)
            return answers[key] ?? .refused(404)
        }
    }

    private func client(_ fake: FakeMusicBrainz) -> SongLinksClient {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("songlinks-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return SongLinksClient(get: { await fake.get($0, $1) }, folder: folder)
    }

    private func data(_ text: String) -> MusicBrainzClient.Answer { .data(Data(text.utf8)) }

    private var search: MusicBrainzClient.Answer {
        data(#"{"recordings":[{"id":"r1","title":"Lamp","artist-credit":[{"name":"Ada"}]}]}"#)
    }

    func testAFullAnswerIsKept() async {
        let fake = FakeMusicBrainz([
            "recording": search,
            "recording/r1": data(#"{"id":"r1","relations":[{"type":"performance","target-type":"work","work":{"id":"w1"}}]}"#),
            "work/w1": data(#"{"relations":[{"type":"performance","attributes":["cover"],"recording":{"id":"c1"}}]}"#),
            "covers": data(#"{"recordings":[{"id":"c1","title":"Lamp","artist-credit":[{"name":"Bo"}]}]}"#),
        ])
        let client = client(fake)
        let first = await client.lookUp(title: "Lamp", artist: "Ada")
        guard case .found(let links, false) = first else { return XCTFail("\(first)") }
        XCTAssertEqual(links.coveredBy.map { $0.artist }, ["Bo"])
        let again = await client.lookUp(title: "Lamp", artist: "Ada")
        XCTAssertEqual(again, first)
        let asked = await fake.asked
        XCTAssertEqual(asked, ["recording", "recording/r1", "work/w1", "covers"])
    }

    func testBusyOrOfflineIsNeverKeptAsNothingFound() async {
        for (answer, expected) in [(MusicBrainzClient.Answer.busy, SongLinksResult.busy),
                                   (.offline, .offline)] {
            let atSearch = client(FakeMusicBrainz(["recording": answer]))
            let first = await atSearch.lookUp(title: "Lamp", artist: "Ada")
            XCTAssertEqual(first, expected)
            let later = client(FakeMusicBrainz(["recording": search, "recording/r1": answer]))
            let second = await later.lookUp(title: "Lamp", artist: "Ada")
            XCTAssertEqual(second, expected)
            let kept = await later.cached(title: "Lamp", artist: "Ada")
            XCTAssertNil(kept)
        }
    }

    func testAPartAnswerIsShownButNotKept() async {
        let client = client(FakeMusicBrainz([
            "recording": search,
            "recording/r1": data(#"{"relations":[{"type":"producer","artist":{"name":"Pat"}},{"type":"performance","target-type":"work","work":{"id":"w1"}}]}"#),
            "work/w1": .busy,
        ]))
        let result = await client.lookUp(title: "Lamp", artist: "Ada")
        guard case .found(let links, true) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(links.credits, [CreditGroup(role: "Producers", names: ["Pat"])])
        let kept = await client.cached(title: "Lamp", artist: "Ada")
        XCTAssertNil(kept)
    }
}
