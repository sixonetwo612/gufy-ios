import XCTest
@testable import GufyPlayer

final class StillRuleTests: XCTestCase {

    // MARK: - StillRule.isStill

    func testIsStill() {
        // No saver, no low power -> not still
        XCTAssertFalse(StillRule.isStill(saver: false, lowPower: false))
        // Saver on -> still
        XCTAssertTrue(StillRule.isStill(saver: true, lowPower: false))
        // Low power on -> still
        XCTAssertTrue(StillRule.isStill(saver: false, lowPower: true))
        // Both on -> still
        XCTAssertTrue(StillRule.isStill(saver: true, lowPower: true))
    }

    // MARK: - StillRule.mayAnimate

    func testMayAnimateOnlyWhenAllClear() {
        // All conditions clear -> may animate
        XCTAssertTrue(StillRule.mayAnimate(
            still: false, reduceMotion: false, playing: true, sceneActive: true
        ))

        // Each individual condition flips to false
        XCTAssertFalse(StillRule.mayAnimate(
            still: true, reduceMotion: false, playing: true, sceneActive: true
        ))
        XCTAssertFalse(StillRule.mayAnimate(
            still: false, reduceMotion: true, playing: true, sceneActive: true
        ))
        XCTAssertFalse(StillRule.mayAnimate(
            still: false, reduceMotion: false, playing: false, sceneActive: true
        ))
        XCTAssertFalse(StillRule.mayAnimate(
            still: false, reduceMotion: false, playing: true, sceneActive: false
        ))
        // Thumbnail view -> no animation
        XCTAssertFalse(StillRule.mayAnimate(
            still: false, reduceMotion: false, playing: true, sceneActive: true, thumbnail: true
        ))
    }

    // MARK: - StillRule.mayBlur

    func testMayBlur() {
        XCTAssertFalse(StillRule.mayBlur(still: true))
        XCTAssertTrue(StillRule.mayBlur(still: false))
    }

    // MARK: - StillRule.progressInterval

    func testProgressInterval() {
        XCTAssertEqual(StillRule.progressInterval(still: true), 1.0)
        XCTAssertEqual(StillRule.progressInterval(still: false), 0.5)
    }

    // MARK: - LookStore saver + theme persistence

    @MainActor
    func testSaverDefaultsOffAndKeepsTheme() {
        let suite = "StillRuleTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Could not create user defaults suite")
            return
        }

        let store = LookStore(defaults: defaults)

        // Default saver is off
        XCTAssertFalse(store.saver)

        // Set theme to midnight; palette should reflect it
        store.setTheme(.midnight)
        XCTAssertEqual(store.palette, LookTheme.midnight.palette)

        // Turn saver on: palette switches to black
        store.setSaver(true)
        XCTAssertTrue(store.saver)
        XCTAssertEqual(store.palette, LookTheme.black.palette)

        // Theme is still midnight
        XCTAssertEqual(store.theme, .midnight)

        // UserDefaults wrote the saver key
        XCTAssertTrue(defaults.bool(forKey: LookKeys.saver))

        // Turn saver off: palette returns to theme's palette
        store.setSaver(false)
        XCTAssertEqual(store.palette, LookTheme.midnight.palette)

        // Clean up
        defaults.removePersistentDomain(forName: suite)
    }
}