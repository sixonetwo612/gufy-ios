import XCTest

// The "Music videos" row on an artist page, in the demo (-FakePlex: made-up videos, no network).
// Nothing is tapped: that would leave the app for YouTube.
final class ArtistVideosUITests: XCTestCase {
    func testArtistPageShowsMusicVideos() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "artist:Aurora Vale"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        let summary = app.descendants(matching: .any).matching(identifier: "artistSummary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 60))
        let card = app.descendants(matching: .any).matching(identifier: "videoCard.Paper Lanterns").firstMatch
        var tries = 0
        while !(card.exists && card.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertTrue(card.label.contains("opens YouTube"))
        app.swipeUp()   // the row is last on the page: bring all of it into the picture
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "artist-music-videos"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
