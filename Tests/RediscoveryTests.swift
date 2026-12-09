import XCTest
@testable import GufyPlayer

// Batch 9d, B1: pins Rediscovery. Skipped until B1 builds it (remove the skip line in setUpWithError).
final class RediscoveryTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9d B1: Rediscovery not built yet")
    }

    private func utc(_ id: String = "UTC") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: id)!
        return c
    }

    private let now = 1_800_000_000
    private let day = 86_400

    private func usage(total: Int, last30: Int = 0, daysAgo: Int) -> TrackUsage {
        TrackUsage(last30: last30, old: total, total: total, lastPlayed: daysAgo < 0 ? 0 : now - daysAgo * day)
    }

    func testDayKey() {
        XCTAssertEqual(Rediscovery.dayKey(Date(timeIntervalSince1970: 1_765_238_400), calendar: utc()), "2025-12-09")
        XCTAssertEqual(Rediscovery.dayKey(Date(timeIntervalSince1970: 1_765_238_399), calendar: utc()), "2025-12-08")
        XCTAssertEqual(Rediscovery.dayKey(Date(timeIntervalSince1970: 1_765_238_399), calendar: utc("Asia/Tokyo")), "2025-12-09")
    }

    func testReason() {
        XCTAssertEqual(Rediscovery.reason(plays: 12, lastPlayed: 1_700_000_000, calendar: utc()),
                       "Played 12 times, last in November 2023.")
        XCTAssertEqual(Rediscovery.reason(plays: 1, lastPlayed: 1_700_000_000, calendar: utc()),
                       "Played once, last in November 2023.")
        XCTAssertEqual(Rediscovery.reason(plays: 2, lastPlayed: 1_701_388_800, calendar: utc()),
                       "Played twice, last in December 2023.")
        XCTAssertEqual(Rediscovery.reason(plays: 2, lastPlayed: 1_701_388_800, calendar: utc("America/New_York")),
                       "Played twice, last in November 2023.")
    }

    func testOnlyForgottenSongsCount() {
        let u: [String: TrackUsage] = [
            "a": usage(total: 10, daysAgo: 100),            // forgotten
            "b": usage(total: 4, daysAgo: 200),             // too few plays
            "c": usage(total: 20, daysAgo: 10),             // played lately
            "d": usage(total: 8, last30: 1, daysAgo: 95),   // a play in the last 30 days
            "e": usage(total: 7, daysAgo: 200),             // not playable
            "f": usage(total: 9, daysAgo: -1),              // never played
            "g": usage(total: 6, daysAgo: 89),              // one day short
        ]
        let playable: Set<String> = ["a", "b", "c", "d", "f", "g"]
        for d in ["2026-12-09", "2026-12-10", "2027-01-01"] {
            let pick = Rediscovery.pick(usage: u, playable: playable, day: d, now: now, calendar: utc())
            XCTAssertEqual(pick?.trackKey, "a")
            XCTAssertEqual(pick?.day, d)
            XCTAssertEqual(pick?.plays, 10)
            XCTAssertEqual(pick?.lastPlayed, now - 100 * day)
            XCTAssertEqual(pick?.reason, Rediscovery.reason(plays: 10, lastPlayed: now - 100 * day, calendar: utc()))
        }
    }

    func testExactlyNinetyDaysCounts() {
        let pick = Rediscovery.pick(usage: ["a": usage(total: 5, daysAgo: 90)], playable: ["a"], day: "x",
                                    now: now, calendar: utc())
        XCTAssertEqual(pick?.trackKey, "a")
    }

    func testNothingForgotten() {
        XCTAssertNil(Rediscovery.pick(usage: ["c": usage(total: 20, daysAgo: 10)], playable: ["c"], day: "x",
                                      now: now, calendar: utc()))
        XCTAssertNil(Rediscovery.pick(usage: [:], playable: [], day: "x", now: now, calendar: utc()))
    }

    func testSameDaySameSongAndPoolOrder() {
        let u: [String: TrackUsage] = ["x": usage(total: 30, daysAgo: 100), "y": usage(total: 20, daysAgo: 100),
                                       "z": usage(total: 10, daysAgo: 100), "w": usage(total: 10, daysAgo: 100)]
        let pool = ["x", "y", "w", "z"]   // most plays first, ties by key
        for d in ["2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12"] {
            let expected = pool[Int(Format.fnv1a64(d) % UInt64(pool.count))]
            let first = Rediscovery.pick(usage: u, playable: Set(pool), day: d, now: now, calendar: utc())
            let again = Rediscovery.pick(usage: u, playable: Set(pool), day: d, now: now, calendar: utc())
            XCTAssertEqual(first?.trackKey, expected)
            XCTAssertEqual(first, again)
        }
    }

    func testPoolKeepsTheMostPlayed() {
        var u: [String: TrackUsage] = [:]
        for i in 0..<40 { u["k\(i)"] = usage(total: 5 + i, daysAgo: 120) }   // totals 5...44
        for n in 0..<50 {
            let pick = Rediscovery.pick(usage: u, playable: Set(u.keys), day: "day\(n)", now: now, calendar: utc())
            XCTAssertGreaterThanOrEqual(pick?.plays ?? 0, 15)   // the top 30 have 15...44 plays
        }
    }
}
