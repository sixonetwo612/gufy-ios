import XCTest

// Queue page on the demo library: drag a song to another place, take a song out of Next up,
// and save the queue as a playlist (no network).
final class QueueEditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Plays the first album and opens the Queue page.
    private func openQueueOfAnAlbum() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let cell = app.descendants(matching: .any).matching(identifier: "albumCell").element(boundBy: 0)
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        cell.tap()
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        play.tap()
        let open = app.buttons["miniPlayerOpen"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let queueButton = app.buttons["queueButton"].firstMatch
        XCTAssertTrue(queueButton.waitForExistence(timeout: 30))
        queueButton.tap()
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["queueRow"].firstMatch.waitForExistence(timeout: 30))
        return app
    }

    // The labels (title and artist) of the Next up rows, top to bottom.
    private func upNext(_ app: XCUIApplication) -> [String] {
        let rows = app.buttons.matching(identifier: "queueRow")
        return (0..<rows.count).map { rows.element(boundBy: $0).label }
    }

    func testDragASongToAnotherPlaceInNextUp() {
        let app = openQueueOfAnAlbum()
        let before = upNext(app)
        XCTAssertGreaterThanOrEqual(before.count, 3)
        let rows = app.buttons.matching(identifier: "queueRow")
        // iOS 27: press, hold and drag the row itself, slowly, to just below the third row.
        let start = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = rows.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 1.0, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.0)
        sleep(1)
        var after = upNext(app)
        if after == before {
            // Older iOS: Edit shows a drag handle on every row.
            app.buttons["Edit"].firstMatch.tap()
            sleep(1)
            let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
            if handles.firstMatch.waitForExistence(timeout: 10), handles.count >= 3 {
                let from = handles.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                let to = handles.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                from.press(forDuration: 0.5, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
            } else {
                print("DEBUGTREE " + app.debugDescription)
            }
            let done = app.buttons["Done"].firstMatch
            if done.exists { done.tap() }
            after = upNext(app)
        }
        XCTAssertEqual(Set(after), Set(before), "the same songs are still next up")
        XCTAssertNotEqual(after, before, "the order changed")
        XCTAssertNotEqual(after.first, before.first, "the first song moved away from the top")
    }

    func testRemoveASongFromNextUp() {
        let app = openQueueOfAnAlbum()
        let before = upNext(app)
        XCTAssertGreaterThanOrEqual(before.count, 2)
        let victim = before[0]
        app.buttons.matching(identifier: "queueRow").element(boundBy: 0).swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        let gone = NSPredicate(block: { _, _ in self.upNext(app).count == before.count - 1 })
        expectation(for: gone, evaluatedWith: nil)
        waitForExpectations(timeout: 15)
        XCTAssertEqual(upNext(app), Array(before.dropFirst()))
        XCTAssertFalse(upNext(app).contains(victim))
    }

    func testSaveTheQueueAsAPlaylist() {
        let app = openQueueOfAnAlbum()
        element(app, "queueMenu").tap()
        let save = element(app, "queueSavePlaylist")
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        let nameField = app.textFields["saveQueueName"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        // The field starts with a suggested name: clear it, then type our own.
        nameField.tap()
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 80))
        nameField.typeText("Queue Test Mix")
        element(app, "saveQueueConfirm").tap()
        // The sheet closes; the Queue page is back.
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: nameField)
        waitForExpectations(timeout: 20)

        // Saving again offers the new playlist under "Or add to a playlist".
        element(app, "queueMenu").tap()
        let again = element(app, "queueSavePlaylist")
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()
        XCTAssertTrue(app.staticTexts["Queue Test Mix"].firstMatch.waitForExistence(timeout: 15))
    }
}
