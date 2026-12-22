import XCTest
import AVFoundation
@testable import GufyPlayer

final class AutoMixTransitionTests: XCTestCase {
    static let now = 1_800_000_000
    static let hashA = "0123456789abcdef0123456789abcdef"
    static let hashB = "fedcba9876543210fedcba9876543210"
    static let device = "gufy-ios-1b2c3d4e-0000-4000-8000-000000000001"

    private func make(at: Int = AutoMixTransitionTests.now, from: String = hashA, to: String = hashB,
                      device: String = AutoMixTransitionTests.device, seconds: Double = 8,
                      outcome: TransitionOutcome = .pending, skipAfter: Double? = nil,
                      preset: String? = "smooth", bars: Double? = nil, confidence: Double? = nil) -> AutoMixTransition? {
        return AutoMixTransition.make(id: "5d1f4a3e-0000-4000-8000-000000000001", device: device, at: at,
                                      fromSong: from, toSong: to, engine: "v7p10", preset: preset, kind: "blend",
                                      bars: bars, seconds: seconds, confidence: confidence, fallback: false,
                                      source: "server", route: "speaker", context: "other", shuffle: true,
                                      outcome: outcome, skipAfter: skipAfter, now: Self.now)
    }

    private func keys(_ event: AutoMixTransition) throws -> Set<String> {
        let data = try JSONEncoder().encode(event)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return Set(json.keys)
    }

    func testEncodingGivesExactlyTheContractKeys() throws {
        let plain = try XCTUnwrap(make())
        XCTAssertEqual(try keys(plain), ["id", "device", "app", "at", "from_song", "to_song", "engine", "preset", "kind",
                                         "seconds", "fallback", "source", "route", "context", "shuffle", "outcome", "no_learn"])
        var full = try XCTUnwrap(make(outcome: .skippedEarly, skipAfter: 12.5, bars: 8, confidence: 0.5))
        full.thumb = 1
        full.planId = "plan-1"
        full.tempoChange = -3
        full.keyRelation = "fifth"
        XCTAssertEqual(try keys(full), ["id", "device", "app", "at", "from_song", "to_song", "plan_id", "engine", "preset",
                                        "kind", "bars", "seconds", "tempo_change", "key_relation", "confidence", "fallback",
                                        "source", "route", "context", "shuffle", "outcome", "thumb", "skip_after", "no_learn"])
    }

    func testOutcomeWordsMatchTheServer() throws {
        let event = try XCTUnwrap(make(outcome: .skippedDuring, skipAfter: 3))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        XCTAssertEqual(json["outcome"] as? String, "skipped_during")
        XCTAssertEqual(json["app"] as? String, "ios")
        XCTAssertEqual(json["from_song"] as? String, Self.hashA)
    }

    func testSecondsAreClampedAndRounded() {
        XCTAssertEqual(make(seconds: 130)?.seconds, 120)
        XCTAssertEqual(make(seconds: -1)?.seconds, 0)
        XCTAssertEqual(make(seconds: 7.456)?.seconds, 7.46)
    }

    func testBadHashesAreRefused() {
        XCTAssertNil(make(from: String(Self.hashA.dropLast())))                  // 31 characters
        XCTAssertNil(make(to: Self.hashB.uppercased()))
    }

    func testDeviceRule() {
        XCTAssertNotNil(make(device: Self.device))
        XCTAssertNil(make(device: "bad id!"))
        XCTAssertNil(make(device: ""))
        XCTAssertNil(make(device: String(repeating: "a", count: 65)))
    }

    func testTimeWindow() {
        XCTAssertNil(make(at: Self.now - 31 * 86_400))
        XCTAssertNotNil(make(at: Self.now - 29 * 86_400))
        XCTAssertNil(make(at: Self.now + 301))
        XCTAssertNotNil(make(at: Self.now + 299))
    }

    func testBadOptionalTextIsLeftOutAndNumbersAreClamped() throws {
        let event = try XCTUnwrap(make(preset: "has space", bars: 100, confidence: 2))
        XCTAssertNil(event.preset)
        XCTAssertEqual(event.bars, 64)
        XCTAssertEqual(event.confidence, 1)
    }

    func testSkipAfterOnlyWithSkipOutcomes() throws {
        var event = try XCTUnwrap(make())
        XCTAssertTrue(event.isValid(now: Self.now))
        event.outcome = .kept
        event.skipAfter = 5
        XCTAssertFalse(event.isValid(now: Self.now))
        event.outcome = .skippedEarly
        XCTAssertTrue(event.isValid(now: Self.now))
        event.skipAfter = 21_601
        XCTAssertFalse(event.isValid(now: Self.now))
        // make() drops a skip_after that does not fit the outcome.
        XCTAssertNil(make(outcome: .kept, skipAfter: 5)?.skipAfter)
        XCTAssertEqual(make(outcome: .skippedDuring, skipAfter: 5)?.skipAfter, 5)
    }

    func testThumbMustBeOneOrMinusOne() throws {
        var event = try XCTUnwrap(make())
        event.thumb = 1
        XCTAssertTrue(event.isValid(now: Self.now))
        event.thumb = -1
        XCTAssertTrue(event.isValid(now: Self.now))
        event.thumb = 0
        XCTAssertFalse(event.isValid(now: Self.now))
    }

    func testEventSurvivesAJsonRoundTrip() throws {
        var event = try XCTUnwrap(make(outcome: .skippedEarly, skipAfter: 12.5))
        event.thumb = 1
        let back = try JSONDecoder().decode(AutoMixTransition.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(back, event)
    }

    // MARK: the outcome

    private func check(_ leave: NextSongLeave, end: Double, _ outcome: TransitionOutcome?, _ after: Double?,
                       file: StaticString = #filePath, line: UInt = #line) {
        let got = AutoMixTransition.outcome(for: leave, transitionEndsAt: end)
        XCTAssertEqual(got?.0, outcome, file: file, line: line)
        XCTAssertEqual(got?.skipAfter, after, file: file, line: line)
    }

    func testOutcomeTableForABlendThatEndsAtEightSeconds() {
        check(.skipped(at: 3), end: 8, .skippedDuring, 3)
        check(.skipped(at: 8), end: 8, .skippedEarly, 8)
        check(.skipped(at: 17.9), end: 8, .skippedEarly, 17.9)
        check(.skipped(at: 18), end: 8, .kept, nil)
        check(.previous(at: 5), end: 8, .replayed, nil)
        check(.playedOut, end: 8, .playedOut, nil)
        check(.stopped(at: 30), end: 8, .kept, nil)
        check(.stopped(at: 12), end: 8, nil, nil)
    }

    func testOutcomeTableForACut() {
        check(.skipped(at: 9.99), end: 0, .skippedEarly, 9.99)
        check(.skipped(at: 10), end: 0, .kept, nil)
        check(.skipped(at: -2), end: 0, .skippedEarly, 0)
    }

    func testRouteWords() {
        XCTAssertEqual(AutoMixTransition.route(for: .builtInSpeaker), "speaker")
        XCTAssertEqual(AutoMixTransition.route(for: .builtInReceiver), "speaker")
        XCTAssertEqual(AutoMixTransition.route(for: .headphones), "headphones")
        XCTAssertEqual(AutoMixTransition.route(for: .usbAudio), "headphones")
        XCTAssertEqual(AutoMixTransition.route(for: .bluetoothA2DP), "bluetooth")
        XCTAssertEqual(AutoMixTransition.route(for: .bluetoothLE), "bluetooth")
        XCTAssertEqual(AutoMixTransition.route(for: .bluetoothHFP), "bluetooth")
        XCTAssertEqual(AutoMixTransition.route(for: .airPlay), "airplay")
        XCTAssertEqual(AutoMixTransition.route(for: .carAudio), "carplay")
        XCTAssertEqual(AutoMixTransition.route(for: .HDMI), "other")
        XCTAssertEqual(AutoMixTransition.route(for: nil), "other")
    }
}
