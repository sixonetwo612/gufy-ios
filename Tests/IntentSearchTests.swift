import XCTest
@testable import GufyPlayer

final class IntentSearchTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(IntentSearch.normalize("  The Beatles "), "beatles")
        XCTAssertEqual(IntentSearch.normalize("Beyoncé"), "beyonce")
        XCTAssertEqual(IntentSearch.normalize("AC/DC"), "acdc")
        XCTAssertEqual(IntentSearch.normalize("Guns N' Roses"), "guns n roses")
        XCTAssertEqual(IntentSearch.normalize("Sgt. Pepper's"), "sgt peppers")
        XCTAssertEqual(IntentSearch.normalize("The"), "the")
        XCTAssertEqual(IntentSearch.normalize(""), "")
        XCTAssertEqual(IntentSearch.normalize("Hello   World"), "hello world")
    }

    private func rank(_ items: [String], _ query: String, limit: Int = 10) -> [String] {
        IntentSearch.rank(items, query: query, limit: limit, name: { $0 })
    }

    func testTiersAndLimit() {
        let names = ["Abbey Road", "The Road", "Road to Nowhere", "Crossroads", "Back to the Road"]
        XCTAssertEqual(rank(names, "road"),
                       ["The Road", "Road to Nowhere", "Abbey Road", "Back to the Road", "Crossroads"])
        XCTAssertEqual(rank(names, "road", limit: 2), ["The Road", "Road to Nowhere"])
    }

    func testAccentsAndWordOrder() {
        XCTAssertEqual(rank(["Beyoncé", "Beyond"], "beyonce"), ["Beyoncé"])
        XCTAssertEqual(rank(["Guns N' Roses", "Roses"], "roses guns"), ["Guns N' Roses"])
    }

    func testTiesKeepInputOrder() {
        XCTAssertEqual(rank(["Blue B", "Blue A"], "blue"), ["Blue B", "Blue A"])
        XCTAssertEqual(rank(["The Road", "Roadhouse"], "the road"), ["The Road", "Roadhouse"])
    }

    func testEmptyQuery() {
        XCTAssertEqual(rank(["x"], "   "), [])
    }
}
