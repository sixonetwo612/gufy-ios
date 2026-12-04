import XCTest
import AppIntents
@testable import GufyPlayer

final class IntegrationIntentsTests: XCTestCase {
    // Apple allows at most 10 App Shortcuts per app; more and Shortcuts drops them all.
    func testAppShortcutCountIsWithinAppleLimit() {
        XCTAssertLessThanOrEqual(GufyShortcuts.appShortcuts.count, 10)
    }

    // The queue places are the two ways to add to the queue.
    func testQueuePlaces() {
        XCTAssertEqual(QueuePlace.allCases.count, 2)
        XCTAssertNotNil(QueuePlace(rawValue: "next"))
        XCTAssertNotNil(QueuePlace(rawValue: "last"))
    }
}
