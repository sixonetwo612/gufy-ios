import XCTest

// Picks a sort on the Albums page and checks the first album changes and the choice is kept.
final class LibrarySortUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        app.tabBars.buttons["Albums"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "albumSortMenu").firstMatch
            .waitForExistence(timeout: 60))
        return app
    }

    private func firstAlbum(_ app: XCUIApplication) -> String {
        let cell = app.descendants(matching: .any).matching(identifier: "albumCell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        return cell.label
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pick(_ name: String, in app: XCUIApplication) {
        app.descendants(matching: .any).matching(identifier: "albumSortMenu").firstMatch.tap()
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        attachScreenshot(named: "42-album-sort-menu")
        item.tap()
    }

    func testYearSortChangesFirstAlbumAndSurvivesRelaunch() {
        var app = launch()
        pick("Title", in: app)
        sleep(1)
        let byTitle = firstAlbum(app)
        pick("Year", in: app)
        sleep(2)
        let byYear = firstAlbum(app)
        XCTAssertNotEqual(byTitle, byYear)

        app.terminate()
        app = launch()
        sleep(2)
        XCTAssertEqual(firstAlbum(app), byYear)
    }
}
