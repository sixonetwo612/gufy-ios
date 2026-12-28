import XCTest

// Jumps to a row in Settings with the search button instead of swiping through the long list.
// Swiping got very slow on busy CI runners (up to 45 s a swipe) and tests timed out. Every wait
// is bounded, and the element tree is attached to the test if something is missing.
extension XCTestCase {
    func jumpToSetting(_ app: XCUIApplication, search: String, resultId: String) {
        func any(_ id: String) -> XCUIElement {
            return app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func attachTree(_ name: String) {
            let a = XCTAttachment(string: app.debugDescription)
            a.name = name
            a.lifetime = .keepAlways
            add(a)
        }
        let searchButton = any("settingsSearchButton")
        if !searchButton.waitForExistence(timeout: 20) { attachTree("no-search-button") }
        XCTAssertTrue(searchButton.exists)
        searchButton.tap()
        let field = any("settingsSearchField")
        if !field.waitForExistence(timeout: 20) { attachTree("no-search-field") }
        XCTAssertTrue(field.exists)
        // The search page shows a placeholder button until it is tapped (a TextField built during the
        // push looped layout on CI); the tap swaps in the real, focused TextField with the same id.
        field.tap()
        let input = app.textFields["settingsSearchField"]
        if !input.waitForExistence(timeout: 20) { attachTree("no-search-input") }
        if !app.keyboards.firstMatch.waitForExistence(timeout: 20) { attachTree("no-keyboard") }
        input.typeText(search)
        // Typing can get lost when the keyboard has only just come up: the field stays empty and the
        // whole list stays. Check what the field holds; if it is wrong, clear it and type once more.
        let holds = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", search), object: input)
        if XCTWaiter().wait(for: [holds], timeout: 5) != .completed {
            // An empty field reports its placeholder as the value; deleting then does nothing.
            let wrong = input.value as? String ?? ""
            XCTContext.runActivity(named: "search field holds '\(wrong)', typing '\(search)' again") { _ in
                input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: wrong.count))
                input.typeText(search)
            }
        }
        let result = any("settingsSearchResult-\(resultId)")
        if !result.waitForExistence(timeout: 20) { attachTree("no-search-result") }
        XCTAssertTrue(result.exists)
        result.tap()
    }
}
