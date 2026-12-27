import XCTest

// Contact sheet Home: the "Cover of the day" chip opens its album.
final class CoverOfDayUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    func testChipOpensTheAlbum() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", "contact"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        XCTAssertTrue(element(app, "skin.home.contact").waitForExistence(timeout: 60))
        let chip = element(app, "contactCoverOfDay")
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        XCTAssertGreaterThanOrEqual(chip.frame.height, 43.5)
        settle()
        attachScreenshot(named: "cover-of-day-home")
        chip.tap()
        XCTAssertTrue(element(app, "skin.album.contact").waitForExistence(timeout: 20))
    }
}
