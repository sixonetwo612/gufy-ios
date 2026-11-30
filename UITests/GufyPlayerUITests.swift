import XCTest

final class GufyPlayerUITests: XCTestCase {
    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLaunchAndPlay() {
        let app = XCUIApplication()
        app.launch()

        let playButton = app.buttons["playButton"]
        XCTAssertTrue(playButton.waitForExistence(timeout: 10))
        attachScreenshot(named: "01-home")

        playButton.tap()
        sleep(1)
        attachScreenshot(named: "02-playing")
    }
}
