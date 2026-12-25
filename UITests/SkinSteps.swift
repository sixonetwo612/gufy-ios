import XCTest

// Steps shared by the looks' screenshot tests (SkinsUITests, SkinsRichArtUITests, SkinsLargeTextUITests).
protocol SkinSteps: XCTestCase {}

extension SkinSteps {
    func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // A short settle so art is on screen before a screenshot.
    func settle() { Thread.sleep(forTimeInterval: 3) }

    func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    // Opens the full-art album and plays it; leaves the album page on screen.
    func openAlbumAndPlay(_ app: XCUIApplication, skin: String) {
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "skin.album.\(skin)").waitForExistence(timeout: 15))
        play.tap()
        settle()
    }

    // Opens Now Playing (it may open by itself after Play) and waits for the look's screen.
    func openNowPlaying(_ app: XCUIApplication, skin: String) {
        let now = element(app, "skin.nowplaying.\(skin)")
        if !now.waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(now.waitForExistence(timeout: 15))
    }

    // Each look has its own close button id; try them all, else swipe the screen down.
    func closeNowPlaying(_ app: XCUIApplication, skin: String) {
        let now = element(app, "skin.nowplaying.\(skin)")
        for id in ["nowPlayingClose", "skinClose", "skinCloseButton"] {
            let close = element(app, id)
            if close.waitForExistence(timeout: 3) && close.isHittable {
                close.tap()
                break
            }
        }
        if now.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.2))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.95)))
        }
        sleep(1)
    }

    // The looks use one of two ids for the album page's back button.
    func goBack(_ app: XCUIApplication) {
        let named = element(app, "skinBackButton")
        let back = named.waitForExistence(timeout: 3) ? named : element(app, "skinBack")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the album page has a back button")
        back.tap()
    }

    // One look's album page, Now Playing and Home, saved as <prefix>-<look>-album, -nowplaying and -home.
    func shootLook(_ skin: String, prefix: String, extra: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", skin, "-OpenPage", "album:album-1"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()

        openAlbumAndPlay(app, skin: skin)
        attachScreenshot(named: "\(prefix)-\(skin)-album")

        openNowPlaying(app, skin: skin)
        settle()
        attachScreenshot(named: "\(prefix)-\(skin)-nowplaying")

        closeNowPlaying(app, skin: skin)
        goBack(app)     // a look's album page has no tab bar
        tapTab(app, "Home")
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "\(prefix)-\(skin)-home")
    }
}
