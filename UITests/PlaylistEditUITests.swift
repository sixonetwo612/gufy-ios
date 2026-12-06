import XCTest

// Fake library: make a playlist, see it, rename it, delete it (no network).
final class PlaylistEditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testCreateRenameDeletePlaylist() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "playlist:p1"]
        app.launch()
        // The page opens on the Playlists tab with a playlist inside; go back to the list.
        XCTAssertTrue(element(app, "playlistMenu").waitForExistence(timeout: 60))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let add = element(app, "newPlaylist")
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        add.tap()
        let nameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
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
        renameField.tap()
        renameField.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        renameField.typeText("Renamed Mix")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.navigationBars["Renamed Mix"].waitForExistence(timeout: 10))

        // Delete it.
        element(app, "playlistMenu").tap()
        element(app, "deletePlaylist").tap()
        let confirm = app.buttons["confirmDeletePlaylist"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(element(app, "newPlaylist").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Renamed Mix"].exists)
    }
}
