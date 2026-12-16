import XCTest

// Batch 9d: with -FakeWeather (a made-up rainy night) Home shows the weather and time mix card.
// Note: under -FakeWeather the card shows even when no song has traits.
final class WeatherMixUITests: XCTestCase {
    func testWeatherMixCardOnHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeWeather"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let card = app.descendants(matching: .any).matching(identifier: "weatherMixShelf").firstMatch
        var tries = 0
        while !card.exists && tries < 6 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "weatherMixPlay").firstMatch.exists)
    }
}
