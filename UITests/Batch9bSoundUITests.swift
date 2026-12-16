import XCTest

// Batch 9b: the "Headphones and sleep" section in Settings: crossfeed and soundbed options show and hide with their toggles.
final class Batch9bSoundUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240      // CI run 49035026425: still working at the 3-minute default on a slow runner
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Toggles are switches: flip one only when it is not already in the wanted state.
    private func setToggle(_ app: XCUIApplication, _ id: String, search: String, resultId: String, on: Bool) {
        let toggle = app.switches[id]
        // Rows off screen are not in the tree: jump to the row with Settings search.
        if !(toggle.exists && toggle.isHittable) { jumpToSetting(app, search: search, resultId: resultId) }
        _ = toggle.waitForExistence(timeout: 10)
        XCTAssertTrue(toggle.exists, id)
        // Let the list stop moving, then tap the switch itself at the row's right side; tap once more if it missed.
        Thread.sleep(forTimeInterval: 1.5)
        let want = on ? "1" : "0"
        for _ in 0..<2 where toggle.exists && (toggle.value as? String) != want {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: toggle)
            _ = XCTWaiter().wait(for: [done], timeout: 4)
        }
    }

    // Rows below the screen are not in the tree yet: jump to the row with Settings search.
    private func reveal(_ app: XCUIApplication, _ id: String, search: String, resultId: String) -> Bool {
        if element(app, id).waitForExistence(timeout: 5) { return true }
        jumpToSetting(app, search: search, resultId: resultId)
        return element(app, id).waitForExistence(timeout: 10)
    }

    func testHeadphonesAndSleepSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Start from off (earlier runs may have left a value behind).
        setToggle(app, "crossfeedToggle", search: "crossfeed", resultId: "sound.crossfeed", on: false)
        XCTAssertFalse(element(app, "crossfeedStrengthPicker").exists)
        XCTAssertFalse(element(app, "crossfeedHeadphonesToggle").exists)

        setToggle(app, "crossfeedToggle", search: "crossfeed", resultId: "sound.crossfeed", on: true)
        XCTAssertTrue(reveal(app, "crossfeedStrengthPicker", search: "crossfeed strength", resultId: "sound.crossfeedStrength"), "crossfeedStrengthPicker")
        XCTAssertTrue(reveal(app, "crossfeedHeadphonesToggle", search: "only on headphones", resultId: "sound.crossfeedHeadphones"))

        setToggle(app, "crossfeedToggle", search: "crossfeed", resultId: "sound.crossfeed", on: false)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "crossfeedStrengthPicker"))
        expectation(for: gone, evaluatedWith: element(app, "crossfeedHeadphonesToggle"))
        waitForExpectations(timeout: 20)   // slow runners take 1-3 s per UI query

        setToggle(app, "soundbedToggle", search: "sleep soundbed", resultId: "sleep.soundbed", on: true)
        XCTAssertTrue(reveal(app, "soundbedKindPicker", search: "soundbed sound", resultId: "sleep.soundbedKind"), "soundbedKindPicker")
        XCTAssertTrue(reveal(app, "soundbedMinutesPicker", search: "soundbed length", resultId: "sleep.soundbedMinutes"))

        // Both on for the picture.
        setToggle(app, "crossfeedToggle", search: "crossfeed", resultId: "sound.crossfeed", on: true)
        XCTAssertTrue(reveal(app, "crossfeedStrengthPicker", search: "crossfeed strength", resultId: "sound.crossfeedStrength"), "crossfeedStrengthPicker")
        attach("settings-headphones-sleep")

        // Put both back to off.
        setToggle(app, "crossfeedToggle", search: "crossfeed", resultId: "sound.crossfeed", on: false)
        setToggle(app, "soundbedToggle", search: "sleep soundbed", resultId: "sleep.soundbed", on: false)
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
