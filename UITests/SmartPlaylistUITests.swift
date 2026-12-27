import XCTest

// Makes a smart playlist, sees its songs, and puts it in a new folder.
final class SmartPlaylistUITests: XCTestCase {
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

    func testMakeASmartPlaylistAndFileIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        // CI runners sometimes stall for 60-90 s, so wait long.
        let tab = app.tabBars.buttons["Playlists"]
        if tab.waitForExistence(timeout: 60) { tab.tap() } else { app.buttons["Playlists"].firstMatch.tap() }
        let new = element(app, "newSmartPlaylist")
        XCTAssertTrue(new.waitForExistence(timeout: 30))
        new.tap()

        let name = element(app, "smartName")
        XCTAssertTrue(name.waitForExistence(timeout: 30))
        name.tap()
        name.typeText("My mix\n")
        element(app, "smartAddRule").tap()
        let year = app.buttons["Year"].firstMatch   // "at least 2000": every made-up song
        XCTAssertTrue(year.waitForExistence(timeout: 20))
        year.tap()
        let count = element(app, "smartCount")
        let fits = expectation(for: NSPredicate(format: "label == %@", "50 songs fit"), evaluatedWith: count)
        wait(for: [fits], timeout: 60)
        attachScreenshot(named: "smart-editor")
        element(app, "smartSave").tap()

        let cell = element(app, "smartPlaylistCell")
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        attachScreenshot(named: "smart-in-list")
        cell.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "trackRow").firstMatch.waitForExistence(timeout: 60))
        attachScreenshot(named: "smart-page")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        cell.press(forDuration: 1.0)
        let move = app.buttons["Move to folder"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 30))
        move.tap()
        let newFolder = app.buttons["New folder…"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 20))
        newFolder.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.typeText("Road trips")
        app.alerts.buttons["Save"].tap()

        let folder = element(app, "folderRow")
        XCTAssertTrue(folder.waitForExistence(timeout: 30))
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        attachScreenshot(named: "smart-in-folder")
        folder.tap()
        XCTAssertTrue(cell.waitForNonExistence(timeout: 20))
        attachScreenshot(named: "smart-folder-closed")
    }

    // Types a sentence and sees it turned into rules.
    func testDescribeASmartPlaylist() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()

        let tab = app.tabBars.buttons["Playlists"]
        if tab.waitForExistence(timeout: 60) { tab.tap() } else { app.buttons["Playlists"].firstMatch.tap() }
        let new = element(app, "newSmartPlaylist")
        XCTAssertTrue(new.waitForExistence(timeout: 30))
        new.tap()

        let field = element(app, "smart.describe")
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("indie, 20 songs, zorp")
        element(app, "smart.describe.fill").tap()

        XCTAssertTrue(element(app, "smartRemoveRule").waitForExistence(timeout: 30))
        let count = element(app, "smartCount")
        let fits = expectation(for: NSPredicate(format: "label ENDSWITH %@", "fit"), evaluatedWith: count)
        wait(for: [fits], timeout: 60)
        attachScreenshot(named: "smart-described")
    }
}
