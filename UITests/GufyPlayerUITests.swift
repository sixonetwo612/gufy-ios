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
        app.launch()
        return app
    }

    // Anything with this accessibility id, whatever kind of element it is.
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Taps a tab. On iOS 26 the bar floats and may not be a "tab bar" for the tests, so fall
    // back to any button with that name, and tap again if the tab did not become selected.
    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        let tab = inBar.waitForExistence(timeout: 10) ? inBar : app.buttons[name].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab \(name) not found")
        tab.tap()
        if !tab.isSelected {
            sleep(1)
            tab.tap()
        }
    }

    // Writes what the app shows into the results, so a failure can be understood without a Mac.
    private func attachTree(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        attachScreenshot(named: name)
    }

    func testEveryScreen() {
        let app = launchFake()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        attachScreenshot(named: "01-home")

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
        // Apple's search box: a search field (or, failing that, a plain text field).
        var field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 15) {
            attachTree(app, named: "search-field-missing")
            field = app.textFields.firstMatch
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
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
        sleep(1)
        attachScreenshot(named: "14-now-playing")

        let shuffle = app.buttons["shuffleButton"].firstMatch
        XCTAssertTrue(shuffle.waitForExistence(timeout: 30))
        shuffle.tap()
        app.buttons["repeatButton"].firstMatch.tap()
        app.buttons["nextButton"].firstMatch.tap()
        sleep(1)
        attachScreenshot(named: "15-now-playing-shuffle")

        // The queue.
        app.buttons["queueButton"].firstMatch.tap()
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "16-queue")
        app.buttons["queueDone"].firstMatch.tap()
        app.buttons["nowPlayingDone"].firstMatch.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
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

    // The phase 1 test tone and Share log button live in Settings.
    func testSettingsAndTestTone() {
        let app = launchFake()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()

        let playButton = app.buttons["playButton"]
        XCTAssertTrue(playButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share log"].exists || app.staticTexts["Share log"].exists)
        attachScreenshot(named: "08-settings")

        playButton.tap()
        sleep(1)
        attachScreenshot(named: "09-tone-playing")
    }

    // The sign-in screen while waiting for Plex, with a made-up code (-FakeSignIn: no network).
    func testSignInWaitingScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakeSignIn"]
        app.launch()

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
