import XCTest

// Home's "Release radar" shelf in the demo (-FakeRadar: made-up releases, no network).
// Nothing is tapped: that would leave the app for Apple Music.
final class ReleaseRadarUITests: XCTestCase {
    func testHomeShowsTheShelf() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeRadar"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        XCTAssertTrue(app.staticTexts["Made for you"].waitForExistence(timeout: 90))
        let card = app.descendants(matching: .any).matching(identifier: "releaseCard.Tidewater Letters").firstMatch
        var tries = 0
        while !(card.exists && card.isHittable) && tries < 6 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertTrue(card.label.contains("searches Apple Music"))
        // Bring the whole card above the mini player for the picture.
        if card.frame.maxY > app.frame.height * 0.8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        sleep(2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "home-release-radar"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
