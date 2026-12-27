import XCTest
@testable import GufyPlayer

// Music videos: reading made-up iTunes answers, the YouTube address, and the one-day cache.
final class AppleVideosTests: XCTestCase {
    private var folder: URL!
    private let clock = GufyTestClock()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("videos-test-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func data(_ text: String) -> Data { Data(text.utf8) }

    private func row(_ id: Int, _ title: String, _ date: String) -> String {
        #"{"kind":"music-video","trackId":\#(id),"trackName":"\#(title)","artistName":"Aurora Vale","releaseDate":"\#(date)","trackTimeMillis":201500,"artworkUrl100":"https://is1-ssl.mzstatic.com/a/100x100bb.jpg"}"#
    }

    private func answer(_ rows: [String]) -> String {
        #"{"results":["# + rows.joined(separator: ",") + "]}"
    }

    func testArtistNameMustReallyMatch() {
        let json = data(#"{"results":[{"artistName":"Aurora Valentine","artistId":1},{"artistName":"AURÓRA VALE","artistId":2}]}"#)
        XCTAssertEqual(AppleVideos.artistID(searchJSON: json, name: "Aurora Vale"), 2)
        XCTAssertNil(AppleVideos.artistID(searchJSON: json, name: "Aurora"))
        XCTAssertNil(AppleVideos.artistID(searchJSON: data("<html>"), name: "Aurora Vale"))
    }

    func testVideosNewestFirstWithoutDuplicates() {
        let json = data(answer([
            #"{"wrapperType":"artist","artistId":2}"#,
            row(1, "Old Song", "2018-03-01T12:00:00Z"),
            row(2, "New Song", "2023-05-01T12:00:00Z"),
            row(2, "New Song", "2023-05-01T12:00:00Z"),
            row(3, "old song", "2017-01-01T12:00:00Z"),
        ]))
        let videos = AppleVideos.videos(lookupJSON: json)
        XCTAssertEqual(videos.map { $0.id }, [2, 1])
        XCTAssertEqual(videos.first?.year, 2023)
        XCTAssertEqual(videos.first?.seconds, 201)
        XCTAssertEqual(videos.first?.picture, "https://is1-ssl.mzstatic.com/a/640x360bb.jpg")
    }

    func testAtMostThirty() {
        let rows = (1...40).map { row($0, "Song \($0)", String(format: "2000-01-01T00:%02d:00Z", $0)) }
        let videos = AppleVideos.videos(lookupJSON: data(answer(rows)))
        XCTAssertEqual(videos.count, 30)
        XCTAssertEqual(videos.first?.id, 40)
    }

    func testBrokenOrOddJSONGivesNoVideos() {
        for text in ["", "<html>", "[]", "{}", #"{"results":5}"#, #"{"results":[1,"a",{"kind":"music-video"}]}"#] {
            XCTAssertEqual(AppleVideos.videos(lookupJSON: data(text)), [], text)
        }
    }

    func testYouTubeAddressEncodesEverything() {
        let url = AppleVideos.watchURL(artist: "Sol & Mé+", title: "#1")
        XCTAssertEqual(url?.absoluteString,
                       "https://www.youtube.com/results?search_query=Sol%20%26%20M%C3%A9%2B%20%231%20official%20video")
    }

    func testAnswerIsKeptForADayAndSoIsNone() async {
        let found = answer([row(1, "Old Song", "2018-03-01T12:00:00Z")])
        StubURLProtocol.reset { request in
            if request.url?.path == "/search" { return (200, #"{"results":[{"artistName":"Aurora Vale","artistId":2}]}"#) }
            return (200, found)
        }
        let clock = self.clock
        let client = AppleVideoClient(session: StubURLProtocol.session(), folder: folder, now: { clock.date })
        let first = await client.videos(for: "Aurora Vale")
        XCTAssertEqual(first.map { $0.title }, ["Old Song"])
        _ = await client.videos(for: "aurora vale")
        XCTAssertEqual(StubURLProtocol.requests.count, 2)

        let nobody = await client.videos(for: "Nobody")   // the search answer has no such name
        XCTAssertEqual(nobody, [])
        _ = await client.videos(for: "Nobody")
        XCTAssertEqual(StubURLProtocol.requests.count, 3)

        clock.date = clock.date.addingTimeInterval(24 * 3600 + 1)
        _ = await client.videos(for: "Aurora Vale")
        XCTAssertEqual(StubURLProtocol.requests.count, 5)
    }

    func testFailureIsNotKept() async {
        StubURLProtocol.reset { _ in (500, "") }
        let client = AppleVideoClient(session: StubURLProtocol.session(), folder: folder)
        let found = await client.videos(for: "Aurora Vale")
        XCTAssertEqual(found, [])
        _ = await client.videos(for: "Aurora Vale")
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
    }
}
