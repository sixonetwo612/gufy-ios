import XCTest

// Your art with the made-up manifest (-FakeArt): Aurora Vale / Glass Coast (album-1) has everything
// (moving cover, banner, name logo, era, alternate covers); Night Orchard (album-0) has only a still logo.
final class ArtUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()
        return app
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

    // A short settle so the first video frame is on screen before a screenshot.
    private func settle() { Thread.sleep(forTimeInterval: 3) }

    func testNowPlayingShowsTheMovingCover() {
        let app = launch(["-OpenPage", "album:album-1"])
        // The banner only shows once the made-up art is installed.
        XCTAssertTrue(element(app, "artBanner").waitForExistence(timeout: 60))
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        play.tap()
        if !element(app, "nowPlayingTitle").waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 20))
        settle()
        attachScreenshot(named: "art-now-playing")
    }

    func testAlbumPageShowsBannerAndLogo() {
        let app = launch(["-OpenPage", "album:album-1"])
        XCTAssertTrue(element(app, "artBanner").waitForExistence(timeout: 60))
        let logo = element(app, "artLogo")
        XCTAssertTrue(logo.waitForExistence(timeout: 30))
        // The title stays as the logo's label for VoiceOver.
        XCTAssertEqual(logo.label, "Glass Coast")
        settle()
        attachScreenshot(named: "art-album-banner-logo")
    }

    func testAlbumWithOnlyALogoHasNoBanner() {
        let app = launch(["-OpenPage", "album:album-0"])
        XCTAssertTrue(element(app, "artLogo").waitForExistence(timeout: 60))
        XCTAssertFalse(element(app, "artBanner").exists)
    }

    func testArtistPageShowsTheNewestAlbumsBanner() {
        let app = launch(["-OpenPage", "artist:Aurora Vale"])
        XCTAssertTrue(element(app, "artBanner").waitForExistence(timeout: 60))
        settle()
        attachScreenshot(named: "art-artist-banner")
    }

    func testLooksHasTheArtToggles() {
        let app = launch([])
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "looks", resultId: "looks.open")
        let link = element(app, "looksLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        let toggle = element(app, "artToggle")
        var tries = 0
        while !toggle.waitForExistence(timeout: 3) && tries < 6 {
            app.swipeUp(); tries += 1
        }
        XCTAssertTrue(toggle.exists)
        // The second toggle can sit just below the first: scroll on until it is there.
        let cellular = element(app, "artCellularToggle")
        tries = 0
        while !cellular.waitForExistence(timeout: 2) && tries < 4 {
            app.swipeUp(); tries += 1
        }
        XCTAssertTrue(cellular.exists)
        sleep(1)
        attachScreenshot(named: "art-settings-looks")
    }

    func testArtOffShowsTodaysLook() {
        let app = launch(["-art.enabled", "NO", "-OpenPage", "album:album-1"])
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 60))
        settle()   // time enough for the made-up art to be installed, if it were going to show
        XCTAssertFalse(element(app, "artBanner").exists)
        XCTAssertFalse(element(app, "artLogo").exists)
        XCTAssertTrue(element(app, "albumTitle").exists)
    }
}
