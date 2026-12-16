import XCTest

// Batch 9e: with -FakeSteps the Step tempo card goes straight to 168 steps a minute.
final class StepTempoUITests: XCTestCase {
    func testStepTempoCardRuns() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeSteps", "-b9.stepTempo", "YES"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let card = app.descendants(matching: .any).matching(identifier: "stepTempoCard").firstMatch
        var tries = 0
        while !card.exists && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let start = app.buttons["stepTempoStart"]
        XCTAssertTrue(start.exists)
        XCTAssertEqual(start.label, "Start")
        start.tap()
        XCTAssertTrue(app.staticTexts["168 steps a minute"].waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "step-tempo"; shot.lifetime = .keepAlways; add(shot)
        let stop = app.buttons["stepTempoStart"]
        XCTAssertEqual(stop.label, "Stop")
        stop.tap()
    }
}
