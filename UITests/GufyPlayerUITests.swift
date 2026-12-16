import XCTest

// Opens the app with the built-in fake library (-FakePlex) and attaches a
// screenshot of every screen, so the screens can be checked without a Mac.
final class GufyPlayerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launchFake() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    // Anything with this accessibility id, whatever kind of element it is.
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Pulls the top of the current page (a sheet or Now Playing) down, as a finger would.
    private func pullDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    func testEveryScreen() {
        let app = launchFake()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "heroPlay").waitForExistence(timeout: 10))
        sleep(2)
        attachScreenshot(named: "01-home")
        // The scrolled Home picture is taken at the end of testPlaybackScreens: after a scroll,
        // iOS 26 shrinks the tab bar and a fake swipe back does not always bring it back.

        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 10))
        attachScreenshot(named: "02-albums")

        albumCell.tap()
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "03-album")

        tapTab(app, "Artists")
        let artistCell = element(app, "artistCell")
        XCTAssertTrue(artistCell.waitForExistence(timeout: 10))
        attachScreenshot(named: "04-artists")

        artistCell.tap()
        XCTAssertTrue(element(app, "artistSummary").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "05-artist")

        tapTab(app, "Playlists")
        XCTAssertTrue(element(app, "playlistCell").waitForExistence(timeout: 10))
        attachScreenshot(named: "06-playlists")

        tapTab(app, "Search")
        let field = element(app, "searchField")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        // The keyboard sometimes comes up late on the CI simulator: wait for it, tap again if needed.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { field.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("night")
        XCTAssertTrue(app.staticTexts["Night Orchard"].firstMatch.waitForExistence(timeout: 10))
        attachScreenshot(named: "07-search")
    }

    // Play a song from an album, then look at the mini player, Now Playing and the queue.
    func testPlaybackScreens() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))

        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()

        // The mini player appears above the tab bar and shows a pause button (it is playing).
        let mini = element(app, "miniPlayer")
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 30))
        attachScreenshot(named: "13-mini-player")

        // Skip with the mini player's next button, then pause and play again.
        let miniNext = app.buttons["miniNext"].firstMatch
        XCTAssertTrue(miniNext.waitForExistence(timeout: 30))
        miniNext.tap()
        let miniToggle = app.buttons["miniPlayPause"].firstMatch
        XCTAssertTrue(miniToggle.waitForExistence(timeout: 30))
        miniToggle.tap()
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30))
        miniToggle.tap()
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 30))

        // Now Playing.
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "progressSlider").waitForExistence(timeout: 30))
        // It must be a real slider, not an Alert (an Alert triggers slow UI interruption handling on every tap).
        XCTAssertTrue(app.sliders["progressSlider"].exists)
        sleep(1)
        attachScreenshot(named: "14-now-playing")
        // The More sheet holds shuffle, repeat, like, song info and the rest.
        app.buttons["moreButton"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingMore").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "14b-now-playing-more")
        pullDown(app)

        app.buttons["moreButton"].firstMatch.tap()
        let shuffle = app.buttons["shuffleButton"].firstMatch
        XCTAssertTrue(shuffle.waitForExistence(timeout: 30))
        shuffle.tap()
        app.buttons["repeatButton"].firstMatch.tap()
        sleep(1)
        attachScreenshot(named: "15-now-playing-shuffle")
        pullDown(app)      // close the More sheet
        XCTAssertTrue(app.buttons["nextButton"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["nextButton"].firstMatch.tap()
        sleep(1)
        attachScreenshot(named: "15b-now-playing-after-next")

        // The queue.
        app.buttons["queueButton"].firstMatch.tap()
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "16-queue")
        pullDown(app)      // close the queue
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 10))
        pullDown(app)      // close Now Playing
        XCTAssertTrue(app.buttons["miniPlayerOpen"].firstMatch.waitForExistence(timeout: 30))

        // Home and the album with the song's colour washing the top, mini player in the tab bar.
        tapTab(app, "Home")
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        sleep(2)
        attachScreenshot(named: "17-home-playing")

        // Last step on purpose: scrolling shrinks the tab bar, so no tab is tapped after it.
        app.swipeUp()
        sleep(1)
        attachScreenshot(named: "01b-home-scrolled")
    }

    // The Stats page from Home, then the heart on Now Playing.
    func testStatsPageAndHeart() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let statsButton = app.buttons["statsButton"].firstMatch
        XCTAssertTrue(statsButton.waitForExistence(timeout: 30))
        statsButton.tap()
        XCTAssertTrue(element(app, "statsTotals").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "statsHeatmap").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "18-stats")
        app.swipeUp()
        sleep(1)
        attachScreenshot(named: "18b-stats-lists")
        app.swipeDown()      // back to the top of the page
        pullDown(app)      // pull the Stats page down to close it
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))

        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        app.buttons["moreButton"].firstMatch.tap()
        let heart = app.buttons["likeButton"].firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 30))
        let before = heart.value as? String
        heart.tap()
        sleep(1)
        let after = app.buttons["likeButton"].firstMatch.value as? String
        XCTAssertNotEqual(before, after, "the heart should change when tapped")
        attachScreenshot(named: "19-now-playing-heart")
    }

    // The lyrics page (a built-in fake timed lyric in -FakePlex mode): open it from Now Playing.
    // Made for you, the weekly recap card, a mix page and the recap on the Stats page.
    func testMixesAndRecap() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Made for you"].waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "yourWeekCard").waitForExistence(timeout: 20))
        app.swipeUp(velocity: .slow)
        // Pull back a little so the whole "Made for you" shelf is in view.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        sleep(2)
        attachScreenshot(named: "20-home-mixes")

        element(app, "yourWeekCard").tap()      // opens the Stats page
        XCTAssertTrue(element(app, "recapCard").waitForExistence(timeout: 20))
        sleep(1)
        attachScreenshot(named: "22-stats-recap")
        pullDown(app)

        let card = element(app, "mixCard")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(element(app, "mixTitle").waitForExistence(timeout: 10))
        sleep(2)
        attachScreenshot(named: "21-mix")
    }

    func testLyricsScreen() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        let lyricsButton = app.buttons["lyricsButton"].firstMatch
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 30))
        lyricsButton.tap()
        XCTAssertTrue(element(app, "lyricsScroll").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "lyricsCurrentLine").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "19-lyrics")
        pullDown(app)      // pull the lyrics page down to close it
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
    }

    // Now Playing has no Done button: it closes by pulling it down, and the mini player is back.
    func testNowPlayingClosesByPullingDown() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Done"].exists, "Now Playing should have no Done button")
        // The basics are there, and the extra icons.
        for id in ["previousButton", "playPauseButton", "nextButton", "lyricsButton", "queueButton", "milkButton", "moreButton"] {
            XCTAssertTrue(element(app, id).exists, id)
        }
        sleep(1)
        attachScreenshot(named: "14c-now-playing-pull-down")
        pullDown(app)
        XCTAssertTrue(app.buttons["miniPlayerOpen"].firstMatch.waitForExistence(timeout: 30))
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "nowPlayingTitle"))
        waitForExpectations(timeout: 10)
    }

    // The hidden Close button (what VoiceOver users get) also closes Now Playing, also after a visit to the visualizer.
    func testNowPlayingHiddenCloseButtons() {
        for afterVisualizer in [false, true] {
            let id = "nowPlayingClose"
            let app = launchFake()
            XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
            tapTab(app, "Albums")
            let albumCell = element(app, "albumCell")
            XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
            albumCell.tap()
            let row = app.buttons.matching(identifier: "trackRow").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
            XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
            if afterVisualizer {
                // Same as the visualizer test: go through the visualizer first.
                app.buttons["milkButton"].firstMatch.tap()
                XCTAssertTrue(element(app, "milkPicture").waitForExistence(timeout: 10))
                element(app, "milkPicture").tap()
                XCTAssertTrue(app.buttons["milkClose"].waitForExistence(timeout: 10))
                app.buttons["milkClose"].tap()
                XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 10))
            }
            app.buttons[id].firstMatch.tap()
            XCTAssertTrue(app.buttons["miniPlayerOpen"].firstMatch.waitForExistence(timeout: 30), "\(id) \(afterVisualizer)")
            let gone = NSPredicate(format: "exists == false")
            expectation(for: gone, evaluatedWith: element(app, "nowPlayingTitle"))
            waitForExpectations(timeout: 10)
            tapTab(app, "Home")
            let ok = element(app, "settingsButton").waitForExistence(timeout: 10)
            if !ok { print("DEBUGTREE " + app.debugDescription) }
            XCTAssertTrue(ok, "settings button after \(id) \(afterVisualizer)")
            app.terminate()
        }
    }

    // The Black background setting (set here with a launch argument, as Settings would store it).
    func testNowPlayingWithBlackBackground() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-np.background", "black"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "14d-now-playing-black")
    }

    // Tapping a row must play exactly that row: tap the 3rd song and check it is the one playing.
    func testTappingThirdSongPlaysThirdSong() {
        let app = launchFake()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()

        let rows = app.buttons.matching(identifier: "trackRow")
        XCTAssertTrue(rows.element(boundBy: 0).waitForExistence(timeout: 30))
        XCTAssertGreaterThanOrEqual(rows.count, 3)
        let third = rows.element(boundBy: 2)
        let thirdText = third.label
        third.tap()

        // The mini player's button label holds the title and artist of the song that plays.
        let open = app.buttons["miniPlayerOpen"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        let playing = open.label
        // The row reads "3, Title, Artist, 2:36" (number first); take the title part.
        let parts = thirdText.components(separatedBy: ", ")
        let thirdTitle = parts.count > 1 ? parts[1] : thirdText
        XCTAssertTrue(playing.contains(thirdTitle.trimmingCharacters(in: .whitespaces)),
                      "tapped '\(thirdText)' but '\(playing)' is playing")
    }

    // The Siri shortcuts section of Settings. A test of its own: with the test tone in the same test
    // (two Settings jumps) it hit the 3-minute limit on slow CI runners.
    func testSettingsSiriShortcuts() {
        let app = launchFake()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()

        // Settings is a long list and swiping through it is slow on CI, so jump with search.
        jumpToSetting(app, search: "shortcuts", resultId: "siri.shortcuts")
        sleep(1)
        attachScreenshot(named: "23-settings-siri")
    }

    // The phase 1 test tone and Share log button live in Settings.
    func testTestTone() {
        let app = launchFake()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()

        let playButton = app.buttons["playButton"]
        jumpToSetting(app, search: "test tone", resultId: "tone.play")
        if !playButton.waitForExistence(timeout: 20) { attachTree(app, "no-play-button") }
        XCTAssertTrue(playButton.exists)
        attachScreenshot(named: "08-settings")
        playButton.tap()
        sleep(1)
        attachScreenshot(named: "09-tone-playing")
        // The list is longer now (lyrics switch), so the log button may be below the fold.
        if !(app.buttons["Share log"].exists || app.staticTexts["Share log"].exists) { jumpToSetting(app, search: "share log", resultId: "about.log") }
        XCTAssertTrue(app.buttons["Share log"].waitForExistence(timeout: 5) || app.staticTexts["Share log"].exists)
    }

    // Attaches the element tree so a failure on CI can be understood.
    private func attachTree(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(string: app.debugDescription)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    // The widget preview page (every widget drawn with made-up music).
    func testWidgetPreviews() {
        let app = launchFake()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        jumpToSetting(app, search: "widget preview", resultId: "widgets.preview")
        let link = app.buttons["widgetPreviewLink"]
        if !link.waitForExistence(timeout: 20) { attachTree(app, "no-widget-link") }
        XCTAssertTrue(link.exists)
        link.tap()
        if !element(app, "widgetPreview").waitForExistence(timeout: 20) { attachTree(app, "no-widget-page") }
        sleep(1)
        attachScreenshot(named: "24-widgets")
        app.swipeUp()
        attachScreenshot(named: "24b-widgets-lower")
    }

    // The sign-in screen while waiting for Plex, with a made-up code (-FakeSignIn: no network).
    func testSignInWaitingScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakeSignIn"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        XCTAssertTrue(element(app, "pinCode").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "openPlexPage").exists)
        XCTAssertTrue(element(app, "codeHint").exists)
        attachScreenshot(named: "10-sign-in-waiting")

        // The short-code fallback, with a made-up 4-character code.
        element(app, "useCodeInstead").tap()
        XCTAssertTrue(app.staticTexts["K7QD"].waitForExistence(timeout: 10))
        attachScreenshot(named: "12-sign-in-code")

        app.buttons["Cancel"].tap()
        XCTAssertTrue(element(app, "signInButton").waitForExistence(timeout: 10))
        attachScreenshot(named: "11-sign-in")
    }
}
