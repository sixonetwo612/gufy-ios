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
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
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

    // Keeps the page's element tree with the test result, and prints it, so a failure shows what was on screen.
    private func attachTree(_ app: XCUIApplication, named name: String) {
        let tree = app.debugDescription
        print("DEBUGTREE " + name + " " + tree)
        let attachment = XCTAttachment(string: tree)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Waits (up to `seconds`) until the Next up order differs from `before`. No fixed sleeps.
    private func waitForNewOrder(_ app: XCUIApplication, differentFrom before: [String], seconds: TimeInterval) -> Bool {
        // A real reorder: the same songs, in another order (an empty list mid-animation does not count).
        let changed = NSPredicate(block: { _, _ in
            let now = self.upNext(app)
            return now.count == before.count && now != before && Set(now) == Set(before)
        })
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: seconds)
        return result == .completed
    }

    // Waits until the first Next up row has stopped moving (the sheet is no longer sliding or settling).
    private func waitForRowToSettle(_ row: XCUIElement) {
        var last = CGRect.null
        var steady = 0
        let end = Date().addingTimeInterval(15)
        while steady < 3 && Date() < end {
            let frame = row.exists ? row.frame : CGRect.zero
            if frame == last && row.isHittable { steady += 1 } else { steady = 0 }
            last = frame
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    func testDragASongToAnotherPlaceInNextUp() {
        let app = openQueueOfAnAlbum()
        let before = upNext(app)
        XCTAssertGreaterThanOrEqual(before.count, 3)
        let rows = app.buttons.matching(identifier: "queueRow")
        // iOS 27: press, hold and drag the row itself, slowly, to just below the third row.
        // The first try on a freshly started app is the one that used to miss, so try up to three times,
        // waiting for the order to change after each (the drop animates for a moment).
        var after = before
        for attempt in 1...3 {
            waitForRowToSettle(rows.element(boundBy: 0))
            let start = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = rows.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            // Hold 3 s before moving: in a freshly launched app the first lift starts late, and a 1 s press moved
            // before the row was picked up (first drag missed in 9 of 9 CI runs; 3 s worked first time, 2026-12-14).
            print("DRAG attempt \(attempt) start \(Date())")
            start.press(forDuration: 3.0, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.0)
            if waitForNewOrder(app, differentFrom: before, seconds: 6) { print("DRAG attempt \(attempt) worked"); break }
            print("DRAG attempt \(attempt) did not change the order")
            attachTree(app, named: "queue-after-drag-attempt-\(attempt)")
        }
        after = upNext(app)
        if after == before {
            // Older iOS: Edit shows a drag handle on every row.
            let edit = app.buttons["Edit"].firstMatch
            let hasEdit = edit.waitForExistence(timeout: 5)
            if hasEdit { edit.tap() }
            let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
            if handles.firstMatch.waitForExistence(timeout: 10), handles.count >= 3 {
                let from = handles.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                let to = handles.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                from.press(forDuration: 0.5, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
                _ = waitForNewOrder(app, differentFrom: before, seconds: 6)
            } else {
                attachTree(app, named: "queue-no-reorder-handles")
            }
            // "Done" also closes the whole Queue page, so only press it after Edit was pressed.
            let done = app.buttons["Done"].firstMatch
            if hasEdit, done.exists { done.tap() }
            after = upNext(app)
        }
        if after == before { attachTree(app, named: "queue-final-state") }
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
        // Only the rows on screen exist, so a row from below can slide in: check the top moved up by one,
        // not the row count. One cheap label read per poll (reading every row could hang the wait).
        let first = app.buttons.matching(identifier: "queueRow").element(boundBy: 0)
        let moved = NSPredicate(format: "label == %@", before[1])
        expectation(for: moved, evaluatedWith: first)
        waitForExpectations(timeout: 15)
        let after = upNext(app)
        XCTAssertEqual(Array(after.prefix(before.count - 2)), Array(before.dropFirst().prefix(before.count - 2)))
        XCTAssertFalse(after.contains(victim))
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
