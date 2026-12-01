import XCTest
@testable import GufyPlayer

final class RecapRadioTests: XCTestCase {
    func testWeeklyScheduleDueAfterSevenDays() {
        let now = 2_000_000_000
        XCTAssertTrue(RecapSchedule.isDue(generatedAt: nil, now: now))
        XCTAssertFalse(RecapSchedule.isDue(generatedAt: now - 6 * 86_400, now: now))
        XCTAssertTrue(RecapSchedule.isDue(generatedAt: now - 7 * 86_400, now: now))
    }

    func testBusiestHour() {
        var grid = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        XCTAssertNil(RecapPrompt.busiestHour(grid))
        grid[0][21] = 2
        grid[3][21] = 3
        grid[4][8] = 4
        XCTAssertEqual(RecapPrompt.busiestHour(grid), 21)
        XCTAssertEqual(RecapPrompt.hourText(21), "9pm")
        XCTAssertEqual(RecapPrompt.hourText(0), "12am")
    }

    func testSummaryText() {
        let text = RecapPrompt.summary(weekSeconds: 7_260, weekPlays: 40, streak: 3, busiestHour: 21,
                                       artists: ["Aya", "Bo"], songs: ["One", "Two"])
        XCTAssertEqual(text, """
            This week: 40 plays, 121 minutes listened.
            Top artists: Aya, Bo.
            Top songs: One, Two.
            Listening streak: 3 days.
            Busiest hour: 9pm.
            """)
    }

    func testCleanTrimsAndCaps() {
        XCTAssertEqual(RecapPrompt.clean("  \"Hello\" \n", limit: 20), "Hello")
        XCTAssertEqual(RecapPrompt.clean("abcdef", limit: 3), "abc")
    }

    func testNearestAddress() {
        let server = PlexServer(name: "S", uri: "http://10.0.0.2:32400", machine: "m", remote: false, token: "")
        XCTAssertEqual(PlexRadio.nearestURL(server: server, key: "123", limit: 40),
                       "http://10.0.0.2:32400/library/metadata/123/nearest?limit=40")
    }

    func testNearestParsesSongsAndDropsTheSeed() async throws {
        func item(_ key: String, _ title: String) -> String {
            #"{"ratingKey":"\#(key)","title":"\#(title)","Media":[{"Part":[{"key":"/library/parts/\#(key)/file.flac"}]}]}"#
        }
        let body = #"{"MediaContainer":{"Metadata":["# + item("1", "Seed") + "," + item("2", "Near") + "]}}"
        StubURLProtocol.reset { _ in (200, body) }
        let client = PlexClient(clientID: "test-client", session: StubURLProtocol.session(), retryDelay: 0.01)
        let server = PlexServer(name: "S", uri: "http://10.0.0.2:32400", machine: "m", remote: false, token: "tok")
        let found = try await client.nearest(server: server, trackKey: "1", limit: 20)
        XCTAssertEqual(found.map(\.key), ["2"])
        XCTAssertEqual(StubURLProtocol.requests.first?.url?.path, "/library/metadata/1/nearest")
    }
}
