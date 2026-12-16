import XCTest

// Fake library: the two import pages open (from the launch flag and from Settings) and show their controls.
final class ImportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    func testPlaylistPageControls() {
        let app = launch("import:playlist")
        XCTAssertTrue(element(app, "importPlaylistPage").waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "importFileButton").exists)
        XCTAssertTrue(element(app, "importPasteField").exists)
        XCTAssertTrue(element(app, "importPasteButton").exists)
        sleep(1)
        attachScreenshot(named: "import-playlist")
    }

    func testPastedUnknownSongIsNotFound() {
        let app = launch("import:playlist")
        XCTAssertTrue(element(app, "importPlaylistPage").waitForExistence(timeout: 60))
        let field = element(app, "importPasteField")
        field.tap()
        field.typeText("zzqx")
        // The keyboard may cover the button: dismiss it by tapping the page title area first.
        app.navigationBars.firstMatch.tap()
        let button = element(app, "importPasteButton")
        var tries = 0
        while !(button.exists && button.isHittable) && tries < 5 { app.swipeUp(); tries += 1 }
        button.tap()
        // "zzqx" reads as one wanted song (plain line) that is not in the library.
        XCTAssertTrue(app.staticTexts["0 of 1 songs found"].waitForExistence(timeout: 15))
    }

    func testHistoryPageControls() {
        let app = launch("import:history")
        XCTAssertTrue(element(app, "importHistoryPage").waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "importHistoryFileButton").exists)
        XCTAssertTrue(element(app, "importHistoryRemoveButton").exists)
        sleep(1)
        attachScreenshot(named: "import-history")
    }

    func testPagesOpenFromSettings() {
        for (link, page, entry) in [("importPlaylistLink", "importPlaylistPage", "import.playlist"), ("importHistoryLink", "importHistoryPage", "import.history")] {
            let app = XCUIApplication()
            app.launchArguments = ["-FakePlex"]
            app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
            app.launchRetrying()
            let settings = element(app, "settingsButton")
            XCTAssertTrue(settings.waitForExistence(timeout: 60))
            settings.tap()
            jumpToSetting(app, search: "import", resultId: entry)
            let row = element(app, link)
            XCTAssertTrue(row.waitForExistence(timeout: 20))
            row.tap()
            XCTAssertTrue(element(app, page).waitForExistence(timeout: 10))
            app.terminate()
        }
    }
}
