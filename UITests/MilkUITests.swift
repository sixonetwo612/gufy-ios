import XCTest

// The full-screen Milk visualizer in the demo (-FakePlex): play a song, open Now Playing, open Milk,
// look at the picture and the buttons, close it, then look at its settings.
final class MilkUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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

    // The star's label changes a moment after the tap on a slow runner, so wait for it.
    private func waitForStar(_ star: XCUIElement, _ value: String) {
        let predicate = NSPredicate(format: "value == %@", value)
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: star)], timeout: 10)
        XCTAssertEqual(result, .completed, "star value is \(String(describing: star.value)), wanted \(value)")
    }

    func testMilkViewAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        // Play a song.
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))

        // Now Playing, then the full-screen visualizer.
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        let milkButton = app.buttons["milkButton"].firstMatch
        XCTAssertTrue(milkButton.waitForExistence(timeout: 10))
        milkButton.tap()
        XCTAssertTrue(element(app, "milkPicture").waitForExistence(timeout: 10))
        sleep(3)
        attachScreenshot(named: "30-milk")
        // A later frame in portrait: shapes and rings should look round, not squashed.
        sleep(4)
        attachScreenshot(named: "milk-round")

        // Tap: the buttons and the name show.
        element(app, "milkPicture").tap()
        XCTAssertTrue(app.buttons["milkClose"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["milkNext"].exists)
        XCTAssertTrue(app.buttons["milkPrev"].exists)
        sleep(1)
        attachScreenshot(named: "30b-milk-overlay")

        // The star keeps the showing look as a favourite: tap it and it reads "starred", tap again and it does not.
        let star = app.buttons["milkStar"]
        XCTAssertTrue(star.waitForExistence(timeout: 10))
        XCTAssertEqual(star.value as? String, "not starred")
        star.tap()
        waitForStar(star, "starred")
        attachScreenshot(named: "30d-milk-starred")
        star.tap()
        waitForStar(star, "not starred")
        app.buttons["milkClose"].tap()

    }

    // The Milk settings row, in its own test: with the picture test it took 150-180 s on CI
    // (the picture is drawn in software there), right at the time limit.
    func testMilkSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        jumpToSetting(app, search: "quality", resultId: "viz.quality")
        let quality = element(app, "milkQualityPicker")
        if !quality.waitForExistence(timeout: 20) {
            let a = XCTAttachment(string: app.debugDescription)
            a.name = "no-milk-quality"
            a.lifetime = .keepAlways
            add(a)
        }
        XCTAssertTrue(quality.exists)
        sleep(1)
        attachScreenshot(named: "30c-milk-settings")
    }
}
