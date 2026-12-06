import XCTest
@testable import GufyPlayer

// Slowed and sped-up modes (Sources/Core/PlaybackSpeed.swift).
final class PlaybackSpeedTests: XCTestCase {
    func testLabels() {
        XCTAssertEqual(PlaybackSpeed.shortLabel(1.0), "1×")
        XCTAssertEqual(PlaybackSpeed.shortLabel(0.8), "0.8×")
        XCTAssertEqual(PlaybackSpeed.shortLabel(0.85), "0.85×")
        XCTAssertEqual(PlaybackSpeed.shortLabel(1.25), "1.25×")
        XCTAssertEqual(PlaybackSpeed.label(1.0), "Normal")
        XCTAssertEqual(PlaybackSpeed.label(0.8), "Slowed 0.8×")
        XCTAssertEqual(PlaybackSpeed.label(1.25), "Sped up 1.25×")
    }

    func testChosen() {
        let defaults = UserDefaults(suiteName: "PlaybackSpeedTests")!
        defaults.removePersistentDomain(forName: "PlaybackSpeedTests")
        XCTAssertEqual(PlaybackSpeed.chosen(defaults), 1.0)
        XCTAssertFalse(PlaybackSpeed.keepsPitch(defaults))
        defaults.set(0.85, forKey: PlaybackSpeed.key)
        XCTAssertEqual(PlaybackSpeed.chosen(defaults), 0.85)
        defaults.set(3.0, forKey: PlaybackSpeed.key)
        XCTAssertEqual(PlaybackSpeed.chosen(defaults), 1.0)
    }

    func testWallSeconds() {
        XCTAssertEqual(PlaybackSpeed.wallSeconds(10, speed: 0.8), 12.5, accuracy: 1e-9)
        XCTAssertEqual(PlaybackSpeed.wallSeconds(10, speed: 1.25), 8, accuracy: 1e-9)
        XCTAssertEqual(PlaybackSpeed.wallSeconds(10, speed: 0), 10, accuracy: 1e-9)
    }

    // The hand-over's fallback start time is wall clock: what is left of the song divided by the speed.
    func testPlannedHostFollowsSpeed() {
        XCTAssertEqual(BlendHandover.plannedHost(converted: nil, now: 8, stopAt: 100, position: 98, speed: 0.8),
                       10.5, accuracy: 1e-9)
        XCTAssertEqual(BlendHandover.plannedHost(converted: nil, now: 8, stopAt: 100, position: 98, speed: 1.25),
                       9.6, accuracy: 1e-9)
        // The item's clock already runs at the speed: it is used when it agrees with the fallback.
        XCTAssertEqual(BlendHandover.plannedHost(converted: 10.52, now: 8, stopAt: 100, position: 98, speed: 0.8),
                       10.52, accuracy: 1e-9)
        XCTAssertEqual(BlendHandover.plannedHost(converted: 10.0, now: 8, stopAt: 100, position: 98, speed: 0.8),
                       10.5, accuracy: 1e-9)
    }
}
