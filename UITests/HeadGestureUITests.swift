import XCTest

// Nod to like, shake to skip, in the demo (-FakePlex -FakeHead): the Settings switch, and a made-up nod
// (-FakeHeadGesture nod) that likes the playing song and shows the banner.
final class HeadGestureUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeHead"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()
        return app
    }

    // Opens Settings and finds the switch (jumping there with Settings search).
    private func openSwitch(_ app: XCUIApplication) -> XCUIElement {
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        let toggle = app.switches["headGesturesSwitch"]
        if !(toggle.exists && toggle.isHittable) {
            jumpToSetting(app, search: "nod", resultId: "np.headGestures")
        }
        if !toggle.waitForExistence(timeout: 10) {
            // Busy CI runners: the jump sometimes lands before the row is built; search once more.
            jumpToSetting(app, search: "nod", resultId: "np.headGestures")
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)   // let the list stop moving
        return toggle
    }

    // Flips the switch at the row's right side and waits for the wanted value.
    private func flip(_ toggle: XCUIElement, to want: String) {
        for _ in 0..<2 where (toggle.value as? String) != want {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: toggle)
            _ = XCTWaiter().wait(for: [done], timeout: 4)
        }
        XCTAssertEqual(toggle.value as? String, want)
    }

    func testSwitchIsOffByDefaultAndTurnsOn() {
        let app = launch(["-ResetHeadGestures"])
        var toggle = openSwitch(app)
        XCTAssertEqual(toggle.value as? String, "0", "off by default")
        flip(toggle, to: "1")
        app.terminate()

        // It stays on after a restart.
        let again = launch()
        toggle = openSwitch(again)
        XCTAssertEqual(toggle.value as? String, "1", "stayed on")
        flip(toggle, to: "0")   // back to off for the other tests
    }

    func testFakeShakeSkipsToTheNextSong() {
        // The switch is turned on through the launch arguments (argument domain), so nothing is saved
        // and no other test sees it. A shake, not a nod: FakeLibrary marks some songs liked already, and a nod
        // on a liked song only taps (no banner); the nod itself is pinned by HeadGestureTests.
        let app = launch(["-FakeHeadGesture", "shake", "-head.gestures.on", "YES"])
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))

        // The made-up shake arrives 1.5 s after the tracker starts; the banner follows.
        let banner = app.staticTexts["Skipped with a shake"]
        if !banner.waitForExistence(timeout: 15) {
            let texts = app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label)
            XCTFail("no shake banner; visible texts: \(texts)")
        }
    }
}
