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
        // On a stalled simulator the field can exist before it has keyboard focus, and typing then fails
        // ("Neither element nor any descendant has keyboard focus"). Wait for the keyboard; tap the field if it is late.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 10) {
            field.tap()
            if !app.keyboards.firstMatch.waitForExistence(timeout: 20) { attachTree("no-keyboard") }
        }
        field.typeText(search)
        let result = any("settingsSearchResult-\(resultId)")
        if !result.waitForExistence(timeout: 20) { attachTree("no-search-result") }
        XCTAssertTrue(result.exists)
        result.tap()
    }
}
