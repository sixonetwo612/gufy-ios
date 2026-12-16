import XCTest

// Settings > Looks: the theme applies at once, a look can be set at launch, and the theme survives a relaunch.
final class LooksUITests: XCTestCase {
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

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func openLooks(_ app: XCUIApplication) {
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "looks", resultId: "looks.open")
        let link = element(app, "looksLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        XCTAssertTrue(element(app, "theme.velvet").waitForExistence(timeout: 10))
    }

    func testLooksSettingsAndLiveTheme() {
        let app = launch()
        openLooks(app)
        sleep(1)
        attachScreenshot(named: "Looks settings")

        element(app, "theme.midnight").tap()
        sleep(1)
        XCTAssertTrue(element(app, "theme.midnight").isSelected)

        // Back to Settings, close it, and look at the library: no restart needed.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let close = app.buttons["Done"]
        if close.waitForExistence(timeout: 3) { close.tap() } else { pullDown(app) }
        XCTAssertTrue(element(app, "settingsButton").waitForExistence(timeout: 10))
        sleep(2)
        attachScreenshot(named: "Midnight theme")
    }

    func testLaunchWithLookArguments() {
        let app = launch(["-look.theme", "black", "-look.flat", "YES", "-look.font", "rounded"])
        XCTAssertTrue(element(app, "settingsButton").waitForExistence(timeout: 60))
        sleep(3)
        attachScreenshot(named: "Black flat rounded")
    }

    func testThemeSurvivesRelaunch() {
        var app = launch()
        openLooks(app)
        element(app, "theme.forest").tap()
        sleep(1)
        app.terminate()

        app = launch()
        openLooks(app)
        XCTAssertTrue(element(app, "theme.forest").isSelected)
        // Put the default back so later tests start from Velvet.
        element(app, "theme.velvet").tap()
    }

    private func pullDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.1, thenDragTo: end)
    }
}
