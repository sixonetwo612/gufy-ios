import XCTest
@testable import GufyPlayer

// Batch 9a, L1: pins FanCount. Skipped until L1 builds it.
final class FanCountTests: XCTestCase {
    override func setUpWithError() throws { throw XCTSkip("until L1") }

    func testShort() {
        let cases: [(Int, String)] = [
            (-5, "0"), (0, "0"), (950, "950"), (999, "999"), (1000, "1K"), (1234, "1.2K"), (1299, "1.2K"),
            (25_000, "25K"), (25_999, "25.9K"), (250_400, "250K"), (999_999, "999K"), (1_000_000, "1M"),
            (1_234_567, "1.2M"), (12_000_000, "12M"), (150_500_000, "150M"), (1_500_000_000, "1.5B"),
        ]
        for (count, label) in cases {
            XCTAssertEqual(FanCount.short(count), label, "\(count)")
        }
    }

    func testReach() {
        XCTAssertEqual(FanCount.reach(fans: 0), .underground)
        XCTAssertEqual(FanCount.reach(fans: 24_999), .underground)
        XCTAssertEqual(FanCount.reach(fans: 25_000), .rising)
        XCTAssertEqual(FanCount.reach(fans: 499_999), .rising)
        XCTAssertEqual(FanCount.reach(fans: 500_000), .mainstream)
    }

    func testLabels() {
        XCTAssertEqual(ArtistReach.underground.label, "Underground")
        XCTAssertEqual(ArtistReach.rising.label, "Rising")
        XCTAssertEqual(ArtistReach.mainstream.label, "Mainstream")
    }

    func testFansLine() {
        XCTAssertEqual(FanCount.fansLine(1), "1 fan · Underground")
        XCTAssertEqual(FanCount.fansLine(1_234_567), "1.2M fans · Mainstream")
        XCTAssertEqual(FanCount.fansLine(30_000), "30K fans · Rising")
    }
}
