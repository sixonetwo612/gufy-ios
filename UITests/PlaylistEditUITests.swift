import XCTest

// Fake library: make a playlist, see it, rename it, delete it (no network).
final class PlaylistEditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCreateRenameDeletePlaylist() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "playlist:p1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        // The page opens on the Playlists tab with a playlist inside; go back to the list.
        XCTAssertTrue(element(app, "playlistMenu").waitForExistence(timeout: 60))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let add = element(app, "newPlaylist")
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        add.tap()
        let nameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        attachScreenshot(named: "44-new-playlist")
        nameField.typeText("Test Mix")
        app.alerts.buttons["Create"].tap()
        XCTAssertTrue(app.staticTexts["Test Mix"].waitForExistence(timeout: 10))

        // Open it, rename it.
        app.staticTexts["Test Mix"].tap()
        XCTAssertTrue(element(app, "playlistMenu").waitForExistence(timeout: 10))
        element(app, "playlistMenu").tap()
        element(app, "renamePlaylist").tap()
        let renameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(renameField.waitForExistence(timeout: 10))
        // The field starts with the old name: delete it letter by letter.
        renameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        renameField.typeText("Renamed Mix")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.navigationBars["Renamed Mix"].waitForExistence(timeout: 10))
        attachScreenshot(named: "45-playlist-renamed")

        // Delete it.
        element(app, "playlistMenu").tap()
        element(app, "deletePlaylist").tap()
        let confirm = app.buttons.matching(identifier: "confirmDeletePlaylist").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(element(app, "newPlaylist").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Renamed Mix"].exists)
    }
}
