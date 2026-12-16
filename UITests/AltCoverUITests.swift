import XCTest

// Alternate covers on the first fake album: two made-up pictures (-FakeAltCovers), short pace set by launch argument.
final class AltCoverUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(seconds: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAltCovers", "-OpenPage", "album:album-0",
                               "-b9.altCoverSeconds", "\(seconds)"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSlideshowChanges() {
        let app = launch(seconds: 5)
        let frame = element(app, "altCoverFrame")
        XCTAssertTrue(frame.waitForExistence(timeout: 60))
        let first = frame.value as? String
        let deadline = Date().addingTimeInterval(15)
        var changed = false
        while Date() < deadline {
            if (frame.value as? String) != first { changed = true; break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(changed, "the shown picture should change within 15 seconds")
    }

    func testSheetShowsTwoPictures() {
        let app = launch(seconds: 5)
        XCTAssertTrue(element(app, "altCoverFrame").waitForExistence(timeout: 60))
        let button = element(app, "altCoversButton")
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        XCTAssertTrue(element(app, "altCoverThumb").waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "altCoverThumb").count, 2)
    }

    func testOffNeverChanges() {
        let app = launch(seconds: 0)
        let frame = element(app, "altCoverFrame")
        XCTAssertTrue(frame.waitForExistence(timeout: 60))
        let first = frame.value as? String
        Thread.sleep(forTimeInterval: 12)
        XCTAssertEqual(frame.value as? String, first)
    }
}
