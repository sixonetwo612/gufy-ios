import XCTest

// Slowed and sped-up modes in the demo (-FakePlex): pick 0.8x from the More menu, the speed pill shows it,
// pick Normal and the pill goes away.
final class SpeedUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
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

    func testSpeedPill() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "album:album-0"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        // Start a song from the album page and open Now Playing.
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 60))
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))

        // Pick 0.8x from the Speed menu in the More sheet.
        app.buttons["moreButton"].firstMatch.tap()
        let speedMenu = element(app, "speedMenu")
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 30))
        speedMenu.tap()
        let slowed = app.buttons["Slowed 0.8×"].firstMatch
        XCTAssertTrue(slowed.waitForExistence(timeout: 10))
        attachScreenshot(named: "40-speed-menu")
        slowed.tap()

        // Close the sheet by pulling it down from just above the Speed row (inside the sheet, over its top
        // rows); a plain swipe from the screen centre only scrolled it, and the next tap then hit the sheet.
        let menuRow = speedMenu.frame
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let grab = origin.withOffset(CGVector(dx: menuRow.midX, dy: max(menuRow.minY - 100, 120)))
        grab.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: menuRow.midX, dy: app.frame.height - 20)))
        let sheetGone = NSPredicate(format: "exists == false")
        expectation(for: sheetGone, evaluatedWith: speedMenu)
        waitForExpectations(timeout: 15)
        let pill = element(app, "speedPill")
        XCTAssertTrue(pill.waitForExistence(timeout: 15))
        attachScreenshot(named: "41-speed-pill")
        XCTAssertEqual(pill.label, "0.8×")

        // Pick Normal from the pill's own menu: the pill goes away.
        sleep(2)
        pill.tap()
        let normal = app.buttons["Normal"].firstMatch
        XCTAssertTrue(normal.waitForExistence(timeout: 10))
        normal.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: pill)
        waitForExpectations(timeout: 10)
    }
}
