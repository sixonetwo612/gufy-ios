import XCTest
@testable import GufyPlayer

// Pins "Suggest less" and "Never suggest" (Sources/Core/SuggestLess.swift and its store).
final class SuggestLessTests: XCTestCase {
    private func list(_ key: String, _ level: SuggestLevel) -> SuggestLess {
        var list = SuggestLess()
        list.set(key: key, title: "Title", artist: "Artist", level: level, added: 1)
        return list
    }

    private func track(_ key: String, title: String, artist: String) -> Track {
        Track(key: key, title: title, artist: artist, trackArtist: "", album: "Album", albumKey: "a", number: 1,
              disc: 1, durationMs: 200_000, part: "/p/\(key)", container: "flac")
    }

    // MARK: the rules

    // 500 days, many keys: any 3 days in a row hold a "less" song back exactly twice, "never" always,
    // an unknown song never.
    func testRulesOverManyDaysAndKeys() {
        for n in 0..<200 {
            let key = SuggestLess.key(title: "Song \(n)", artist: "Artist \(n % 7)")
            let less = list(key, .less)
            let never = list(key, .never)
            let held = (0..<500).map { less.isHeldBack(key, day: 20_000 + $0) }
            for start in 0..<498 {
                XCTAssertEqual(held[start..<(start + 3)].filter { $0 }.count, 2, "\(key) from day \(start)")
            }
            XCTAssertTrue((0..<500).allSatisfy { never.isHeldBack(key, day: 20_000 + $0) })
            XCTAssertFalse((0..<500).contains { never.isHeldBack(key + "x", day: 20_000 + $0) })
        }
    }

    // Different songs come back on different days.
    func testEachSongGetsItsOwnDays() {
        let letThrough = Set((0..<30).map { n -> Int in
            let key = "song \(n)"
            let less = list(key, .less)
            return (0..<3).first { !less.isHeldBack(key, day: $0) } ?? -1
        })
        XCTAssertEqual(letThrough, [0, 1, 2])
    }

    // These numbers must never change, or every held-back song would get new days.
    func testTheSpreadNeverChanges() {
        XCTAssertEqual(SuggestLess.spread(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(SuggestLess.spread("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(SuggestLess.spread("song a\u{1f}x"), 0x7792_9901_cae9_e710)
    }

    // The day moves on at local midnight.
    func testDayMovesOnAtLocalMidnight() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 7_200))
        let midnight = Date(timeIntervalSince1970: 20_000 * 86_400 - 7_200)
        XCTAssertEqual(SuggestLess.day(of: midnight.addingTimeInterval(-1), timeZone: zone), 19_999)
        XCTAssertEqual(SuggestLess.day(of: midnight, timeZone: zone), 20_000)
    }

    func testSetClearAndUndo() {
        var held = list("k", .less)
        XCTAssertEqual(held.level(for: "k"), .less)
        held.set(key: "k", title: "Title", artist: "Artist", level: .never, added: 2)
        XCTAssertEqual(held.level(for: "k"), .never)
        XCTAssertEqual(held.entries.count, 1)
        let entry = held.entries[0]
        held.clear("k")
        XCTAssertNil(held.level(for: "k"))
        held.restore(entry)
        XCTAssertEqual(held.entries, [entry])
        held.set(key: "", title: "Title", artist: "Artist", level: .never, added: 3)
        XCTAssertEqual(held.entries, [entry])
    }

    // MARK: the song key

    func testEveryUploadOfOneSongCounts() {
        let key = SuggestLess.key(title: "Night Drive", artist: "Some One")
        for (title, artist) in [("night drive", "SOME ONE"), ("02 - Night Drive", "Some One"),
                                ("Some One - Night Drive (prod. X)", "Some One"),
                                ("Night Drive [Official] v2", "Some One"),
                                ("Night Drive", "Some One feat. Other")] {
            XCTAssertEqual(SuggestLess.key(title: title, artist: artist), key, "\(title) / \(artist)")
        }
        XCTAssertNotEqual(SuggestLess.key(title: "Night Drive", artist: "Another"), key)
        XCTAssertNotEqual(SuggestLess.key(title: "Night Drive (Remix)", artist: "Some One"), key)
        XCTAssertNotEqual(SuggestLess.key(title: "Night Drive (Live)", artist: "Some One"), key)
    }

    // MARK: picking

    func testFilteringKeepsOrderAndCanEmptyThePool() {
        let tracks = [track("1", title: "One", artist: "A"), track("2", title: "Two", artist: "A"),
                      track("3", title: "Two", artist: "B"), track("4", title: "two", artist: "a")]
        var held = SuggestLess()
        held.set(key: SuggestLess.key(for: tracks[1]), title: "Two", artist: "A", level: .never, added: 1)
        XCTAssertEqual(held.allowed(tracks, day: 0).map { $0.key }, ["1", "3"])
        XCTAssertEqual(held.allowed([tracks[1], tracks[3]], day: 0), [])
    }

    // Autoplay filters its pool with `allowed` before it picks: a held-back song is never the pick.
    func testAutoplayNeverPicksAHeldBackSong() {
        let tracks = FakeLibrary.big(count: 12).tracks
        var held = SuggestLess()
        for track in tracks.dropFirst(1).prefix(9) {
            held.set(key: SuggestLess.key(for: track), title: track.title, artist: track.shownArtist,
                     level: .never, added: 1)
        }
        let pool = tracks.map { NextSongCandidate(track: $0, traits: nil) }
        let filtered = held.allowed(pool, tracks: tracks, day: 0)
        var context = NextSongContext()
        context.jitter = NextSong.autoplayJitter
        let stillAllowed = Set(tracks.suffix(2).map { $0.key })
        for seed in 0..<200 {
            context.seed = UInt64(seed)
            let picked = NextSong.pick(after: pool[0], pool: filtered, context: context)
            XCTAssertTrue(picked.map { stillAllowed.contains($0) } ?? false, "seed \(seed)")
        }
    }

    // A big library with a few songs held back must filter in good time (it runs off the main thread).
    func testFilteringABigLibraryIsQuickEnough() {
        let tracks = FakeLibrary.big(count: 50_000).tracks
        var held = SuggestLess()
        for track in tracks.prefix(20) {
            held.set(key: SuggestLess.key(for: track), title: track.title, artist: track.shownArtist,
                     level: .never, added: 1)
        }
        let start = Date()
        let kept = held.allowed(tracks, day: 0)
        let seconds = Date().timeIntervalSince(start)
        print("SuggestLess: filtered 50,000 songs in \(String(format: "%.2f", seconds)) s")
        XCTAssertEqual(kept.count, tracks.count - 20)
        XCTAssertLessThan(seconds, 30)   // generous: a Debug build on a slow CI Mac
    }

    // MARK: the store

    // A mix's songs are remembered, and worked out again once a song is held back or put back.
    @MainActor
    func testARememberedMixFollowsTheList() {
        let store = SuggestLessStore(fake: true)
        let songs = [track("1", title: "One", artist: "A"), track("2", title: "Two", artist: "A")]
        let library = UUID()
        var asked = 0
        func shown() -> [String] {
            store.allowed(mix: "m", keys: ["1", "2"], songsID: library) {
                asked += 1
                return songs
            }.map { $0.key }
        }
        XCTAssertEqual(shown(), ["1", "2"])
        XCTAssertEqual(shown(), ["1", "2"])
        XCTAssertEqual(asked, 1)
        store.choose(.never, for: songs[0])
        XCTAssertEqual(shown(), ["2"])
        store.choose(nil, for: songs[0])
        XCTAssertEqual(shown(), ["1", "2"])
        XCTAssertEqual(asked, 3)
    }

    @MainActor
    func testStoreKeepsTheListAndSurvivesADamagedFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let suite = "suggest-less-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer {
            try? FileManager.default.removeItem(at: file)
            defaults.removePersistentDomain(forName: suite)
        }
        try Data("not json".utf8).write(to: file)
        let store = SuggestLessStore(fake: false, file: file, defaults: defaults)
        XCTAssertTrue(store.list.entries.isEmpty)

        let song = track("1", title: "One", artist: "A")
        store.choose(.never, for: song)
        store.flush()
        let again = SuggestLessStore(fake: false, file: file, defaults: defaults)
        XCTAssertEqual(again.level(of: song), .never)

        again.choose(nil, for: song)
        XCTAssertNil(again.level(of: song))
        XCTAssertEqual(again.allowed([song]), [song])
    }
}
