import XCTest
@testable import GufyPlayer

// Listen along: the host's speed worked out from its position reports (Sources/Core/HostSpeed.swift).
final class HostSpeedTests: XCTestCase {
    private var host = HostSpeed()

    // A report `seconds` of server time in, at `position` seconds of the song.
    private func saw(_ seconds: Double, _ position: Double, song: String = "a", playing: Bool = true) {
        host.saw(song: song, positionMs: Int((position * 1000).rounded()), atMs: 1_000_000 + Int64((seconds * 1000).rounded()),
                 playing: playing)
    }

    func testNormalSpeedStaysNormal() {
        for k in 0..<6 {
            saw(Double(k) * 10, Double(k) * 10)
            XCTAssertEqual(host.speed, 1.0)
        }
    }

    func testAFasterHostIsKnownAfterThreeReports() {
        saw(0, 0)
        saw(10, 12.5)
        XCTAssertEqual(host.speed, 1.0)
        saw(20, 25)
        XCTAssertEqual(host.speed, 1.25)
    }

    func testNearbySpeedsAreToldApartDespiteJitter() {
        for speed in [0.8, 0.85] {
            host.reset()
            for k in 0..<8 {
                saw(Double(k) * 10, Double(k) * 10 * speed + (k % 2 == 0 ? -0.1 : 0.1))
                if k >= 2 { XCTAssertEqual(host.speed, speed, "report \(k)") }
            }
        }
    }

    func testAShortSeekNeverChangesTheSpeed() {
        for jump in [2.0, -2.0] {
            host.reset()
            saw(0, 0)
            saw(10, 10)
            saw(20, 20 + jump)          // -2 s looks like 0.8x, once
            saw(30, 30 + jump)
            saw(40, 40 + jump)
            XCTAssertEqual(host.speed, 1.0, "jump \(jump)")
        }
    }

    func testAPauseOrASongChangeDropsTheEstimateButKeepsTheSpeed() {
        saw(0, 0)
        saw(10, 12.5)
        saw(20, 25, playing: false)
        saw(30, 25)
        saw(40, 37.5)
        XCTAssertEqual(host.speed, 1.0)          // one estimate since the pause
        saw(50, 50)
        XCTAssertEqual(host.speed, 1.25)
        saw(60, 0, song: "b")
        saw(70, 10, song: "b")                   // one estimate for 1x
        XCTAssertEqual(host.speed, 1.25)
        saw(75, 15, song: "b", playing: false)
        XCTAssertEqual(host.speed, 1.25)
    }

    func testGapsOutsideFiveToFortySecondsSayNothing() {
        saw(0, 0)
        saw(4, 5)
        saw(8, 10)
        saw(58, 72.5)
        saw(108, 135)
        XCTAssertEqual(host.speed, 1.0)
    }

    func testTheSameReportAgainIsIgnored() {
        saw(0, 0)
        saw(10, 12.5)
        saw(10, 12.5)
        saw(10, 12.5)
        XCTAssertEqual(host.speed, 1.0)
        saw(20, 25)
        XCTAssertEqual(host.speed, 1.25)
    }

    func testTimeGoingBackwardsStartsOver() {
        saw(100, 0)
        saw(110, 12.5)
        saw(50, 100)
        saw(60, 112.5)
        XCTAssertEqual(host.speed, 1.0)
        saw(70, 125)
        XCTAssertEqual(host.speed, 1.25)
    }

    func testBackToNormalAndReset() {
        saw(0, 0)
        saw(10, 12.5)
        saw(20, 25)
        saw(30, 35)
        XCTAssertEqual(host.speed, 1.25)
        saw(40, 45)
        XCTAssertEqual(host.speed, 1.0)
        saw(50, 57.5)
        saw(60, 70)
        XCTAssertEqual(host.speed, 1.25)
        host.reset()
        XCTAssertEqual(host.speed, 1.0)
    }
}
