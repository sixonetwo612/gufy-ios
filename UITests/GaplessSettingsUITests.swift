import XCTest

// The three Playback rows for gapless playback (Settings > Playback).
final class GaplessSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Taps a switch at its right edge, where the control is, and waits for it to show `want`;
    // taps once more if the first tap missed (CI run 49039755239: a tap right after the picker closed did nothing).
    private func tapSwitch(_ toggle: XCUIElement, to want: String) {
        for _ in 0..<2 where (toggle.value as? String) != want {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: toggle)
            _ = XCTWaiter().wait(for: [done], timeout: 6)
        }
    }

    // The row's current text: its value, or else its label.
    private func shown(_ row: XCUIElement) -> String {
        return row.label + " " + ((row.value as? String) ?? "")
    }

    // One test, so the settings are put back the way they were found.
    func testGaplessRows() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Jump (Settings search) so the last of the three rows is on screen.
        let picker = element(app, "songsAheadPicker")
        if !(picker.exists && picker.isHittable) { jumpToSetting(app, search: "songs kept ready", resultId: "playback.songsAhead") }
        _ = picker.waitForExistence(timeout: 10)
        XCTAssertTrue(picker.isHittable)
        sleep(2)   // let the list settle before touching anything

        let gapless = app.switches["gaplessToggle"]
        let skip = app.switches["skipSilenceToggle"]
        XCTAssertTrue(gapless.exists)
        XCTAssertTrue(skip.exists)
        XCTAssertEqual(gapless.value as? String, "1")
        XCTAssertEqual(skip.value as? String, "1")
        XCTAssertTrue(skip.isEnabled)

        // Choose 10 songs.
        picker.tap()
        let ten = app.buttons["10"].firstMatch
        XCTAssertTrue(ten.waitForExistence(timeout: 10))
        ten.tap()
        sleep(2)
        XCTAssertTrue(shown(app.buttons["songsAheadPicker"]).contains("10"))

        // Gapless off: the silence switch is greyed out.
        tapSwitch(app.switches["gaplessToggle"], to: "0")
        XCTAssertEqual(app.switches["gaplessToggle"].value as? String, "0")
        XCTAssertFalse(app.switches["skipSilenceToggle"].isEnabled)

        // Put everything back: gapless on, 5 songs.
        tapSwitch(app.switches["gaplessToggle"], to: "1")
        XCTAssertEqual(app.switches["gaplessToggle"].value as? String, "1")
        XCTAssertTrue(app.switches["skipSilenceToggle"].isEnabled)
        app.buttons["songsAheadPicker"].tap()
        let five = app.buttons["5"].firstMatch
        XCTAssertTrue(five.waitForExistence(timeout: 10))
        five.tap()
    }
}
