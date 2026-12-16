import XCTest

// Batch 9a (B3): the leak-tracker pages, in the demo (-FakePlex), which serves one made-up tracker
// ("Aurora Vale Tracker", sheet id demo-tracker-sheet) without any network.
final class TrackerUITests: XCTestCase {
    private let sheet = "demo-tracker-sheet"

    override func setUp() { continueAfterFailure = false }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // An element with this identifier whose label contains `text`.
    private func element(_ app: XCUIApplication, _ id: String, containing text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, text)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    func testTrackerListShowsTheTracker() {
        let app = launch("tracker:list")
        XCTAssertTrue(element(app, "trackerList").waitForExistence(timeout: 30))
        let tile = element(app, "trackerTile.\(sheet)", containing: "Aurora Vale Tracker")
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "trackerUnseenBadge").exists)
    }

    func testEraGridShowsErasCountsAndNewBadge() {
        let app = launch("tracker:eras:\(sheet)")
        XCTAssertTrue(element(app, "trackerEras").waitForExistence(timeout: 30))
        // "4 songs" (plus " · n playable" once the library matcher works).
        XCTAssertTrue(element(app, "eraTile.Orchard Tapes", containing: "4 songs").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "eraTile.Glass Coast Demos", containing: "2 songs").exists)
        XCTAssertTrue(element(app, "eraNewBadge").exists)
        XCTAssertTrue(element(app, "trackerNewsLink").exists)
    }

    func testOpeningAnEraShowsItsSongs() {
        let app = launch("tracker:era:\(sheet):Orchard Tapes")
        XCTAssertTrue(element(app, "trackerEra").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "eraSong", containing: "Golden Hour").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "eraSong", containing: "Afterglow").exists)
        XCTAssertTrue(element(app, "eraSong", containing: "Hidden Garden").exists)
        // Hidden Garden is not in the library, but the sheet has a link for it.
        XCTAssertTrue(element(app, "songOpenLink").exists)
    }

    func testNewsPageListsItsItems() {
        let app = launch("tracker:news:\(sheet)")
        XCTAssertTrue(element(app, "trackerNews").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "trackerNewsItem", containing: "Glass Coast Demos").waitForExistence(timeout: 10))
        // The list is lazy: scroll until the later items exist.
        for title in ["Afterglow", "Golden Hour"] {
            let item = element(app, "trackerNewsItem", containing: title)
            var tries = 0
            while !item.exists && tries < 5 {
                app.swipeUp()
                tries += 1
            }
            let labels = app.descendants(matching: .any).matching(identifier: "trackerNewsItem").allElementsBoundByIndex.map { $0.label }
            XCTAssertTrue(item.waitForExistence(timeout: 5), "missing news item \(title); rows: \(labels)")
        }
    }

    func testArtistPageShowsTheTrackerRow() {
        let app = launch("artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistName").waitForExistence(timeout: 30))
        let row = element(app, "trackerRow")
        var tries = 0
        while !row.exists && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "trackerErasLink").exists)
        XCTAssertTrue(element(app, "trackerNewsLink").exists)
    }

    // Types into a text field, first clearing what is there.
    private func type(_ text: String, into field: XCUIElement) {
        field.tap()
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    // The add form lives in Settings > Trackers (the tracker list page has no way into it).
    func testAddATrackerByAPastedLink() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        let link = element(app, "trackersLink")
        if !(link.exists && link.isHittable) { jumpToSetting(app, search: "trackers", resultId: "trackers.open") }
        _ = link.waitForExistence(timeout: 10)
        XCTAssertTrue(link.isHittable)
        link.tap()
        XCTAssertTrue(element(app, "trackerSettings").waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "trackerSettingsRow").count, 1)
        element(app, "trackerAdd").tap()

        // Not a Google Sheets link: an error shows and nothing is added.
        let linkField = app.textFields["trackerAddLink"]
        XCTAssertTrue(linkField.waitForExistence(timeout: 10))
        type("https://example.com/not-a-sheet", into: linkField)
        type("Rivergate", into: app.textFields["trackerAddArtist"])
        element(app, "trackerAddConfirm").tap()
        XCTAssertTrue(element(app, "trackerAddError").waitForExistence(timeout: 10))

        // A made-up sheet link: the form closes and the tracker is in the list.
        type("https://docs.google.com/spreadsheets/d/FAKEsheet123/edit#gid=0", into: linkField)
        element(app, "trackerAddConfirm").tap()
        XCTAssertTrue(element(app, "trackerAddLink").waitForNonExistence(timeout: 10))
        let row = element(app, "trackerSettingsRow", containing: "Rivergate Tracker")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "trackerSettingsRow").count, 2)
    }

    func testPlayableFilterShowsOnlyErasWithLibrarySongs() {
        let app = launch("tracker:eras:\(sheet)")
        XCTAssertTrue(element(app, "trackerEras").waitForExistence(timeout: 30))
        // Orchard Tapes has library songs (Golden Hour, Afterglow); Glass Coast Demos has none.
        XCTAssertTrue(element(app, "eraTile.Orchard Tapes").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "eraTile.Glass Coast Demos").exists)
        let before = eraTiles(app).count
        XCTAssertGreaterThanOrEqual(before, 2)

        let filter = element(app, "playableFilter")
        let toggle = app.switches["playableFilter"]
        if toggle.exists { toggle.tap() } else { filter.tap() }
        XCTAssertTrue(element(app, "eraTile.Glass Coast Demos").waitForNonExistence(timeout: 10))
        let after = eraTiles(app).count
        XCTAssertGreaterThanOrEqual(after, 1)
        XCTAssertLessThan(after, before)
        XCTAssertTrue(element(app, "eraTile.Orchard Tapes").exists)
    }

    private func eraTiles(_ app: XCUIApplication) -> [XCUIElement] {
        let predicate = NSPredicate(format: "identifier BEGINSWITH %@", "eraTile.")
        return app.descendants(matching: .any).matching(predicate).allElementsBoundByIndex
    }

    func testSongPlayStartsPlayback() {
        let app = launch("tracker:era:\(sheet):Orchard Tapes")
        XCTAssertTrue(element(app, "trackerEra").waitForExistence(timeout: 30))
        let play = element(app, "songPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 20))
        play.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
    }
}

// Batch 9a screenshots for the CI "screenshots" artifact (kept as attachments on the test result).
final class Batch9aScreenshotUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func launch(_ page: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func shot(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scrollTo(_ app: XCUIApplication, _ item: XCUIElement) {
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 10 {
            app.swipeUp()
            tries += 1
        }
    }

    func testShotTrackerList() {
        let app = launch("tracker:list")
        XCTAssertTrue(element(app, "trackerList").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "trackerTile.demo-tracker-sheet").waitForExistence(timeout: 10))
        shot("9a tracker list")
    }

    func testShotEraGrid() {
        let app = launch("tracker:eras:demo-tracker-sheet")
        XCTAssertTrue(element(app, "eraTile.Orchard Tapes").waitForExistence(timeout: 30))
        shot("9a era grid")
    }

    func testShotEraSongs() {
        let app = launch("tracker:era:demo-tracker-sheet:Orchard Tapes")
        XCTAssertTrue(element(app, "eraSong").waitForExistence(timeout: 30))
        shot("9a era songs")
    }

    func testShotTrackerNews() {
        let app = launch("tracker:news:demo-tracker-sheet")
        XCTAssertTrue(element(app, "trackerNewsItem").waitForExistence(timeout: 30))
        shot("9a tracker news")
    }

    func testShotArtistFansAndShelf() {
        let app = launch("artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistSummary").waitForExistence(timeout: 60))
        let line = element(app, "artistFansLine")
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        shot("9a artist fans line")
        let shelf = element(app, "alsoLikeShelf")
        XCTAssertTrue(shelf.waitForExistence(timeout: 20))
        scrollTo(app, shelf)
        shot("9a artist fans also like shelf")
    }

    func testShotAlbumAlternateCovers() {
        let app = launch("album:album-0", extra: ["-FakeAltCovers"])
        XCTAssertTrue(element(app, "altCoverFrame").waitForExistence(timeout: 60))
        shot("9a album alternate covers")
    }
}
