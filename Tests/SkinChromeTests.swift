import XCTest
@testable import GufyPlayer

@MainActor
final class SkinChromeTests: XCTestCase {
    func testClaimTwiceThenReleaseOnce() {
        let chrome = SkinChrome()
        let page = UUID()
        XCTAssertFalse(chrome.albumOwnsChrome)
        chrome.claim(page)
        chrome.claim(page)
        XCTAssertEqual(chrome.albumOwners, [page])
        chrome.release(page)
        XCTAssertFalse(chrome.albumOwnsChrome)
    }

    func testTwoOwnersBothHaveToLeave() {
        let chrome = SkinChrome()
        let first = UUID(), second = UUID()
        chrome.claim(first)
        chrome.claim(second)
        chrome.release(first)
        XCTAssertTrue(chrome.albumOwnsChrome)
        chrome.release(second)
        XCTAssertFalse(chrome.albumOwnsChrome)
    }
}
