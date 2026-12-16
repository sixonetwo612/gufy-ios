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
        // The field is meant to take focus by itself, but on a slow runner it sometimes does not: tap it again
        // (up to 3 times) until the keyboard is up, so typeText has a focused field.
        var attempts = 0
        while !app.keyboards.firstMatch.waitForExistence(timeout: 5) && attempts < 3 {
            input.tap()
            attempts += 1
        }
        if !app.keyboards.firstMatch.exists { attachTree("no-keyboard") }
        input.typeText(search)
        let result = any("settingsSearchResult-\(resultId)")
        // In run 49821101174 the row was missing for 26 s after typing, then was there for the tap, so
        // the results were just slow (or the typing landed late). Wait, then retype once and wait again.
        if !result.waitForExistence(timeout: 25) {
            attachTree("no-search-result-first-try")
            let current = (input.value as? String) ?? ""
            if current != search {
                input.tap()
                if !current.isEmpty {
                    input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
                }
                input.typeText(search)
            }
            if !result.waitForExistence(timeout: 45) { attachTree("no-search-result") }
        }
        XCTAssertTrue(result.exists)
        result.tap()
    }
}
