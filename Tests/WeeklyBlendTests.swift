import XCTest
@testable import GufyPlayer

// Batch 9c: pins WeeklyBlend (contract, written with it).
final class WeeklyBlendTests: XCTestCase {
    private func day(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s + "T12:00:00Z")!
    }

    private var utc: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func mix(_ id: String, day: String, joined: [String], invited: [String] = [], song: String = "A") -> BlendMix {
        BlendMix(id: id, day: day,
                 members: joined.map { BlendMember(username: $0, joined: true) } + invited.map { BlendMember(username: $0, joined: false) },
                 tasteMatch: 60, togetherSong: nil, togetherArtist: nil,
                 songs: [BlendMixSong(title: song, artist: "X", album: "", from: joined)])
    }

    func testWeekKey() {
        XCTAssertEqual(WeeklyBlend.weekKey(day("2026-12-10"), calendar: utc), "2026-W50")
        XCTAssertEqual(WeeklyBlend.weekKey(day("2026-12-13"), calendar: utc), "2026-W50")
        XCTAssertEqual(WeeklyBlend.weekKey(day("2026-12-14"), calendar: utc), "2026-W51")
        XCTAssertEqual(WeeklyBlend.weekKey(day("2021-01-03"), calendar: utc), "2020-W53")
        XCTAssertEqual(WeeklyBlend.weekKey(day("2024-12-30"), calendar: utc), "2025-W01")
    }

    func testKeepsTheWeeksFirstMix() {
        let first = WeeklyBlend.choose(old: nil, fresh: mix("b1", day: "2026-12-07", joined: ["me", "ana"], song: "A"), week: "2026-W50")
        let again = WeeklyBlend.choose(old: first, fresh: mix("b1", day: "2026-12-08", joined: ["me", "ana"], song: "B"), week: "2026-W50")
        XCTAssertEqual(again.mix.songs.first?.title, "A")
        XCTAssertEqual(again.mix.day, "2026-12-07")
    }

    func testNewWeekTakesTheFreshMix() {
        let old = WeeklyBlend.choose(old: nil, fresh: mix("b1", day: "2026-12-13", joined: ["me", "ana"], song: "A"), week: "2026-W50")
        let next = WeeklyBlend.choose(old: old, fresh: mix("b1", day: "2026-12-14", joined: ["me", "ana"], song: "B"), week: "2026-W51")
        XCTAssertEqual(next.week, "2026-W51")
        XCTAssertEqual(next.mix.songs.first?.title, "B")
    }

    func testMemberChangeTakesTheFreshMix() {
        let old = WeeklyBlend.choose(old: nil, fresh: mix("b1", day: "2026-12-07", joined: ["me"], invited: ["ana"], song: "A"), week: "2026-W50")
        let joined = WeeklyBlend.choose(old: old, fresh: mix("b1", day: "2026-12-08", joined: ["me", "ana"], song: "B"), week: "2026-W50")
        XCTAssertEqual(joined.mix.songs.first?.title, "B")
        // Invites coming and going and name case do not count as a change.
        let invited = WeeklyBlend.choose(old: joined, fresh: mix("b1", day: "2026-12-09", joined: ["ME", "Ana"], invited: ["bo"], song: "C"), week: "2026-W50")
        XCTAssertEqual(invited.mix.songs.first?.title, "B")
    }

    func testStoreSavesAndForgets() {
        let defaults = UserDefaults(suiteName: "WeeklyBlendTests")!
        defaults.removePersistentDomain(forName: "WeeklyBlendTests")
        let store = WeeklyBlendStore(defaults: defaults, calendar: utc)
        XCTAssertEqual(store.weekly(mix("b1", day: "2026-12-07", joined: ["me", "ana"], song: "A"), now: day("2026-12-07")).songs.first?.title, "A")
        XCTAssertEqual(store.weekly(mix("b1", day: "2026-12-09", joined: ["me", "ana"], song: "B"), now: day("2026-12-09")).songs.first?.title, "A")
        store.weekly(mix("b2", day: "2026-12-09", joined: ["me", "bo"]), now: day("2026-12-09"))
        XCTAssertEqual(Set(WeeklyBlendStore(defaults: defaults, calendar: utc).all().keys), ["b1", "b2"])
        store.keepOnly(["b2"])
        XCTAssertEqual(Set(store.all().keys), ["b2"])
        defaults.removePersistentDomain(forName: "WeeklyBlendTests")
    }
}
