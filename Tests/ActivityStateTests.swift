import XCTest
@testable import GufyPlayer

// Batch 8: the Live Activity state keeps decoding old payloads, and the new fields round-trip.
final class ActivityStateTests: XCTestCase {
    private let oldJSON = """
    {"title":"T","artist":"A","isPlaying":true,"elapsed":12.5,"duration":200,"start":700000000}
    """

    func testOldPayloadWithoutBatch8FieldsDecodes() throws {
        let state = try JSONDecoder().decode(GufyActivityAttributes.ContentState.self, from: Data(oldJSON.utf8))
        XCTAssertEqual(state.title, "T")
        XCTAssertNil(state.sleepEnd)
        XCTAssertNil(state.nextTitle)
        XCTAssertNil(state.nextArtist)
        XCTAssertNil(state.lyricLine)
        XCTAssertNil(state.lyricInIsland)
        XCTAssertNil(state.lyricOnLock)
    }

    func testFullStateRoundTrips() throws {
        let state = GufyActivityAttributes.ContentState(
            title: "T", artist: "A", coverFile: "c.jpg", tint: WidgetTint(r: 0.1, g: 0.2, b: 0.3),
            isPlaying: true, elapsed: 5, duration: 100, start: Date(timeIntervalSince1970: 1_000_000),
            liked: true, speed: 1.25, mixAt: Date(timeIntervalSince1970: 1_000_050),
            sleepEnd: Date(timeIntervalSince1970: 1_001_000), nextTitle: "N", nextArtist: "NA",
            lyricLine: "la la", lyricInIsland: true, lyricOnLock: true)
        let data = try JSONEncoder().encode(state)
        let back = try JSONDecoder().decode(GufyActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(back, state)
    }

    func testOptionsOffStateEncodesNoBatch8Keys() throws {
        let state = GufyActivityAttributes.ContentState(
            title: "T", artist: "A", coverFile: nil, tint: nil, isPlaying: true, elapsed: 0, duration: 10,
            start: Date(timeIntervalSince1970: 1), liked: nil, speed: 1, mixAt: nil)
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        for key in ["sleepEnd", "nextTitle", "nextArtist", "lyricLine", "lyricInIsland", "lyricOnLock"] {
            XCTAssertFalse(text.contains(key), key)
        }
    }
}
