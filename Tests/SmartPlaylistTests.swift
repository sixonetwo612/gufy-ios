import XCTest
@testable import GufyPlayer

// Pins smart playlists and folders (Sources/Core/SmartPlaylist*.swift, PlaylistFolders.swift and the store).
final class SmartPlaylistTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC
    private let day = 86_400
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func list(_ rules: [SmartRule], match: SmartPlaylist.Match = .all,
                      order: SmartPlaylist.Order = .library, limit: Int? = nil) -> SmartPlaylist {
        SmartPlaylist(id: UUID(), name: "Test", match: match, rules: rules, order: order, limit: limit)
    }

    private func keys(_ playlist: SmartPlaylist, _ tracks: [Track], _ facts: SmartFacts = SmartFacts()) -> [String] {
        playlist.songs(in: tracks, facts: facts, now: now, calendar: calendar).map { $0.key }
    }

    private func keys(_ rule: SmartRule, _ tracks: [Track], _ facts: SmartFacts = SmartFacts()) -> [String] {
        keys(list([rule]), tracks, facts)
    }

    private func traits(bpm: Double?, lufs: Double = -18, key: Int = 0) -> SongTraits {
        SongTraits(bpm: bpm, key: key, level: 0.2, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: lufs)
    }

    // MARK: rules

    func testTextRulesIgnoreCaseAndAccents() {
        let tracks = [
            Track(key: "1", title: "Café Nights", artist: "Band", trackArtist: "Band & Zoë", album: "One", genre: "Pop"),
            Track(key: "2", title: "Morning", artist: "Other", album: "Two"),
        ]
        XCTAssertEqual(keys(.text(.title, .contains, "CAFE"), tracks), ["1"])
        XCTAssertEqual(keys(.text(.title, .containsNot, "cafe"), tracks), ["2"])
        XCTAssertEqual(keys(.text(.title, .exactly, "cafe nights"), tracks), ["1"])
        XCTAssertEqual(keys(.text(.title, .exactlyNot, "cafe nights"), tracks), ["2"])
        XCTAssertEqual(keys(.text(.artist, .contains, "zoe"), tracks), ["1"])
        XCTAssertEqual(keys(.text(.artist, .exactly, "band"), tracks), ["1"])
        XCTAssertEqual(keys(.text(.artist, .containsNot, "zoe"), tracks), ["2"])
        XCTAssertEqual(keys(.text(.album, .exactly, "two"), tracks), ["2"])
        // Song 2 has no genre, so it fits no genre rule, "is not" included.
        XCTAssertEqual(keys(.text(.genre, .containsNot, "rock"), tracks), ["1"])
        XCTAssertEqual(keys(.text(.genre, .exactlyNot, "rock"), tracks), ["1"])
        // An empty text never fits.
        XCTAssertEqual(keys(.text(.title, .contains, "  "), tracks), [])
        XCTAssertEqual(keys(.text(.title, .containsNot, ""), tracks), [])
    }

    func testAlternativesInTextAndMoodRules() {
        let tracks = [
            Track(key: "1", title: "a", artist: "Nas", genre: "Rap"),
            Track(key: "2", title: "b", artist: "Various", trackArtist: "Mobb Deep", genre: "Rock"),
            Track(key: "3", title: "c", artist: "Nasty C", genre: "Jazz"),
        ]
        XCTAssertEqual(keys(.text(.artist, .exactly, "nas | mobb deep"), tracks), ["1", "2"])
        XCTAssertEqual(keys(.text(.artist, .exactlyNot, "Nas | Mobb Deep"), tracks), ["3"])
        XCTAssertEqual(keys(.text(.genre, .contains, "rap | jazz"), tracks), ["1", "3"])
        XCTAssertEqual(keys(.text(.genre, .containsNot, "rap | jazz"), tracks), ["2"])
        // Empty pieces are dropped; with none left the rule never fits.
        XCTAssertEqual(keys(.text(.genre, .contains, " |  | rock | "), tracks), ["2"])
        XCTAssertEqual(keys(.text(.genre, .contains, " | "), tracks), [])
        XCTAssertEqual(keys(.text(.genre, .containsNot, " |  | "), tracks), [])
        XCTAssertEqual(SmartRule.text(.artist, .exactly, "Nas | Mobb Deep").words,
                       "Artist is \u{201C}Nas\u{201D} or \u{201C}Mobb Deep\u{201D}")

        var facts = SmartFacts()
        facts.traits = ["1": traits(bpm: 100)]   // "chill"
        XCTAssertEqual(keys(.mood("chill | calm"), tracks, facts), ["1"])
        XCTAssertEqual(keys(.mood("calm | chill"), tracks, facts), ["1"])
        XCTAssertEqual(keys(.mood("calm | dark"), tracks, facts), [])
        XCTAssertEqual(SmartRule.mood("chill | calm").words, "Mood: Chill or Calm")
    }

    func testOldRulesAreSavedAsBefore() throws {
        let json = #"[{"text":{"_0":"artist","_1":"contains","_2":"Nas"}},{"mood":{"_0":"chill"}}]"#
        let rules = try JSONDecoder().decode([SmartRule].self, from: Data(json.utf8))
        XCTAssertEqual(rules, [.text(.artist, .contains, "Nas"), .mood("chill")])
        let saved = try JSONDecoder().decode(SmartJSON.self, from: JSONEncoder().encode(rules))
        XCTAssertEqual(saved, try JSONDecoder().decode(SmartJSON.self, from: Data(json.utf8)))
    }

    func testNumberRules() {
        let tracks = [
            Track(key: "1", title: "a", durationMs: 239_000, year: 1999, viewCount: 3),
            Track(key: "2", title: "b", durationMs: 240_000, year: 2005),
            Track(key: "3", title: "c"),
        ]
        XCTAssertEqual(keys(.number(.year, .atLeast(2005)), tracks), ["2"])
        XCTAssertEqual(keys(.number(.year, .atMost(2005)), tracks), ["1", "2"])
        XCTAssertEqual(keys(.number(.year, .between(2005, 1999)), tracks), ["1", "2"])
        // Whole minutes: 3:59 is 3, and a song of unknown length never fits.
        XCTAssertEqual(keys(.number(.minutes, .atMost(3)), tracks), ["1"])
        XCTAssertEqual(keys(.number(.minutes, .atLeast(4)), tracks), ["2"])
        // Never played counts as 0; the app's own count wins when it is higher.
        XCTAssertEqual(keys(.number(.plays, .atMost(0)), tracks), ["2", "3"])
        var facts = SmartFacts()
        facts.plays = ["1": 1, "2": 9]
        XCTAssertEqual(keys(.number(.plays, .atLeast(3)), tracks, facts), ["1", "2"])
        facts.traits = ["1": traits(bpm: 119.6), "2": traits(bpm: nil)]
        XCTAssertEqual(keys(.number(.tempo, .between(120, 120)), tracks, facts), ["1"])
        XCTAssertEqual(keys(.number(.tempo, .atMost(500)), tracks, facts), ["1"])
    }

    func testDateRules() {
        let tracks = [
            Track(key: "1", title: "a", addedAt: 1_800_000_000 - 10 * day),
            Track(key: "2", title: "b", addedAt: 1_800_000_000 - 40 * day),
            Track(key: "3", title: "c"),
        ]
        var facts = SmartFacts()
        facts.lastPlayed = ["1": now.addingTimeInterval(Double(-5 * day)),
                            "2": now.addingTimeInterval(Double(-100 * day))]
        XCTAssertEqual(keys(.addedWithin(days: 30), tracks), ["1"])
        XCTAssertEqual(keys(.addedWithin(days: 100_000), tracks), ["1", "2"])
        XCTAssertEqual(keys(.playedWithin(days: 30), tracks, facts), ["1"])
        XCTAssertEqual(keys(.notPlayedWithin(days: 30), tracks, facts), ["2", "3"])
    }

    // Plays made in another Plex app count too: the later of the two dates wins.
    func testPlexsOwnPlayDateCounts() {
        let tracks = [
            Track(key: "1", title: "a", lastViewedAt: 1_800_000_000 - 3 * day),     // only Plex knows
            Track(key: "2", title: "b", lastViewedAt: 1_800_000_000 - 100 * day),   // ours is newer
            Track(key: "3", title: "c", lastViewedAt: 1_800_000_000 - 2 * day),     // Plex's is newer
            Track(key: "4", title: "d", lastViewedAt: 0),                           // 0 is no date
            Track(key: "5", title: "e", lastViewedAt: 1_800_000_000 - 200 * day),
        ]
        var facts = SmartFacts()
        facts.lastPlayed = ["2": now.addingTimeInterval(Double(-1 * day)),
                            "3": now.addingTimeInterval(Double(-90 * day))]
        XCTAssertEqual(keys(.playedWithin(days: 30), tracks, facts), ["1", "2", "3"])
        XCTAssertEqual(keys(.notPlayedWithin(days: 30), tracks, facts), ["4", "5"])
        let all = list([.playedWithin(days: 30), .notPlayedWithin(days: 30)], match: .any, order: .recentlyPlayed)
        XCTAssertEqual(keys(all, tracks, facts), ["2", "3", "1", "5", "4"])
    }

    func testLikedMoodAndDownloaded() {
        let tracks = [
            Track(key: "1", title: "a", userRating: 10),
            Track(key: "2", title: "b", userRating: 6),
            Track(key: "3", title: "c"),
        ]
        XCTAssertEqual(keys(.liked(true), tracks), ["1"])
        let four = [Track(key: "4", title: "d", userRating: 8)]
        XCTAssertEqual(keys(.liked(true), four), ["4"], "4 stars show a heart, so they are liked here too")
        XCTAssertEqual(keys(.liked(false), four), [])
        XCTAssertEqual(keys(.liked(false), tracks), ["2", "3"])   // unrated songs are not liked
        var facts = SmartFacts()
        facts.likes = ["1": false, "3": true]
        XCTAssertEqual(keys(.liked(true), tracks, facts), ["3"])
        XCTAssertEqual(keys(.liked(false), tracks, facts), ["1", "2"])
        // lufs -18 is energy 0.5; bpm 100 in a major key is "chill". Song 2 and 3 have no traits.
        facts.traits = ["1": traits(bpm: 100)]
        XCTAssertEqual(keys(.mood("chill"), tracks, facts), ["1"])
        XCTAssertEqual(keys(.mood("dark"), tracks, facts), [])
        facts.downloaded = ["2"]
        XCTAssertEqual(keys(.downloaded(true), tracks, facts), ["2"])
        XCTAssertEqual(keys(.downloaded(false), tracks, facts), ["1", "3"])
    }

    func testAllAnyAndNoRules() {
        let tracks = [
            Track(key: "1", title: "red", year: 2000),
            Track(key: "2", title: "red", year: 2020),
            Track(key: "3", title: "blue", year: 2020),
        ]
        let rules: [SmartRule] = [.text(.title, .exactly, "red"), .number(.year, .atLeast(2010))]
        XCTAssertEqual(keys(list(rules, match: .all), tracks), ["2"])
        XCTAssertEqual(keys(list(rules, match: .any), tracks), ["1", "2", "3"])
        XCTAssertEqual(keys(list([], match: .all), tracks), [])
        XCTAssertEqual(keys(list([], match: .any), tracks), [])
    }

    // MARK: order and limit

    func testEveryOrderKeepsTiesInLibraryOrder() {
        let tracks = [
            Track(key: "1", title: "Beta", artist: "Zed", addedAt: 100, viewCount: 2),
            Track(key: "2", title: "alpha", artist: "amy", addedAt: 300, viewCount: 5),
            Track(key: "3", title: "Álpha", artist: "Zed", addedAt: 100, viewCount: 2),
            Track(key: "4", title: "Gamma", artist: "Amy", addedAt: 300, viewCount: 5),
        ]
        var facts = SmartFacts()
        facts.lastPlayed = ["1": now.addingTimeInterval(-100), "3": now.addingTimeInterval(-100),
                            "4": now.addingTimeInterval(-10)]
        facts.traits = ["1": traits(bpm: 120), "3": traits(bpm: 90), "4": traits(bpm: 120)]
        let expected: [SmartPlaylist.Order: [String]] = [
            .library: ["1", "2", "3", "4"],
            .title: ["2", "3", "1", "4"],
            .artist: ["2", "4", "1", "3"],
            .newest: ["2", "4", "1", "3"],
            .mostPlayed: ["2", "4", "1", "3"],
            .leastPlayed: ["1", "3", "2", "4"],
            .recentlyPlayed: ["4", "1", "3", "2"],
            .tempo: ["3", "1", "4", "2"],
        ]
        for (order, want) in expected {
            let playlist = list([.number(.plays, .atLeast(0))], order: order)
            XCTAssertEqual(keys(playlist, tracks, facts), want, "\(order)")
        }
    }

    func testLimitIsAppliedAfterTheSort() {
        let tracks = (1...600).map { Track(key: "\($0)", title: "Song", addedAt: $0) }
        let rule = SmartRule.number(.plays, .atLeast(0))
        XCTAssertEqual(keys(list([rule], order: .newest, limit: 3), tracks), ["600", "599", "598"])
        XCTAssertEqual(keys(list([rule], limit: 0), tracks).count, 1)
        XCTAssertEqual(keys(list([rule], limit: 9_999), tracks).count, 500)
        XCTAssertEqual(keys(list([rule]), tracks).count, 600)
    }

    func testDailyShuffle() {
        let tracks = (1...50).map { Track(key: "\($0)", title: "Song") }
        let playlist = list([.number(.plays, .atLeast(0))], order: .shuffleDaily)
        func order(_ when: Date) -> [String] {
            playlist.songs(in: tracks, facts: SmartFacts(), now: when, calendar: calendar).map { $0.key }
        }
        XCTAssertEqual(order(now), order(now.addingTimeInterval(3_600)), "same all day")
        XCTAssertNotEqual(order(now), order(now.addingTimeInterval(Double(day))), "another order next day")
        XCTAssertNotEqual(order(now), tracks.map { $0.key })
        XCTAssertEqual(Set(order(now)), Set(tracks.map { $0.key }))
    }

    // MARK: saving

    func testUnknownRuleIsKeptAsWritten() throws {
        let json = """
        {"playlists":[
          {"id":"11111111-1111-1111-1111-111111111111","name":"From the future","match":"all","order":"title",
           "rules":[{"weather":{"_0":"rain","strength":2,"on":true,"x":1.5,"none":null}}],"extra":[1,"a"]},
          {"id":"22222222-2222-2222-2222-222222222222","name":"Old","match":"any","order":"library",
           "rules":[{"liked":{"_0":true}}]}],
         "folders":[]}
        """
        let data = Data(json.utf8)
        let library = try JSONDecoder().decode(SmartLibrary.self, from: data)
        XCTAssertEqual(library.playlists.count, 2)
        let future = library.playlists[0]
        XCTAssertTrue(future.needsNewerGufy)
        XCTAssertEqual(future.name, "From the future")
        XCTAssertEqual(future.summary, "Needs a newer Gufy")
        XCTAssertEqual(keys(future, [Track(key: "1", title: "a", userRating: 10)]), [])
        XCTAssertFalse(library.playlists[1].needsNewerGufy)
        XCTAssertEqual(library.playlists[1].rules, [.liked(true)])

        let saved = try JSONEncoder().encode(library)
        let before = try JSONDecoder().decode(SmartJSON.self, from: data)
        let after = try JSONDecoder().decode(SmartJSON.self, from: saved)
        XCTAssertEqual(after, before)
    }

    func testEveryRuleSurvivesARoundTrip() throws {
        let playlist = list([.text(.genre, .containsNot, "x"), .number(.tempo, .between(1, 2)), .addedWithin(days: 1),
                             .playedWithin(days: 2), .notPlayedWithin(days: 3), .liked(false), .mood("calm"),
                             .downloaded(true)], match: .any, order: .shuffleDaily, limit: 25)
        let back = try JSONDecoder().decode(SmartPlaylist.self, from: JSONEncoder().encode(playlist))
        XCTAssertEqual(back, playlist)
    }

    @MainActor
    func testStoreSavesAndReadsADamagedFileAsEmpty() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = UserDefaults(suiteName: "smart-tests")!
        defaults.removePersistentDomain(forName: "smart-tests")
        try Data("not json".utf8).write(to: file)
        let store = SmartPlaylistStore(fake: false, file: file, defaults: defaults)
        XCTAssertEqual(store.library, SmartLibrary())
        store.change { $0.save(list([.liked(true)])) }
        store.flush()
        let again = SmartPlaylistStore(fake: false, file: file, defaults: defaults)
        XCTAssertEqual(again.library, store.library)
        XCTAssertNotNil(defaults.data(forKey: SmartPlaylistStore.backupKey), "for the settings backup")
        XCTAssertTrue(SettingsBackup.keys.contains(SmartPlaylistStore.backupKey))
    }

    // MARK: folders

    func testFolders() {
        var library = SmartLibrary()
        let smart = list([.liked(true)])
        library.save(smart)
        let first = library.addFolder(name: "One")
        let second = library.addFolder(name: "Two")
        library.move("p1", to: first)
        library.move(smart.id.uuidString, to: first)
        library.move("p1", to: second)
        XCTAssertEqual(library.folders[0].items, [smart.id.uuidString], "an item is in one folder only")
        XCTAssertEqual(library.folders[1].items, ["p1"])
        library.move("p1", to: nil)
        XCTAssertNil(library.folder(of: "p1"))
        library.move("gone", to: first)
        library.move("p2", to: first)
        library.prune(plexKeys: ["gone", "p2"], server: "home")
        library.prune(plexKeys: ["p2"], server: "home")
        XCTAssertEqual(library.folders[0].items, [smart.id.uuidString, "p2"])
        library.renameFolder(first, to: "Uno")
        XCTAssertEqual(library.folders[0].name, "Uno")
        library.deleteFolder(first)
        XCTAssertEqual(library.playlists.count, 1, "deleting a folder keeps its playlists")
        library.move(smart.id.uuidString, to: second)
        library.delete(smart.id)
        XCTAssertEqual(library.folders[0].items, [])
    }

    func testPruningNeedsTheSameServerAndSomePlaylists() throws {
        var library = SmartLibrary()
        let folder = library.addFolder(name: "One")
        library.move("1", to: folder)
        library.move("2", to: folder)
        // The first load only records what is there, even if a filed key is missing.
        library.prune(plexKeys: ["1"], server: "home")
        XCTAssertEqual(library.folders[0].items, ["1", "2"])
        library.prune(plexKeys: ["1", "2"], server: "home")
        // Another server, asked twice: the folder keeps the first server's playlists.
        library.prune(plexKeys: ["7"], server: "other")
        library.prune(plexKeys: ["7"], server: "other")
        XCTAssertEqual(library.folders[0].items, ["1", "2"])
        // Back home: recorded first.
        library.prune(plexKeys: ["1", "2"], server: "home")
        // An answer with no playlists prunes nothing and is not remembered.
        library.prune(plexKeys: [], server: "home")
        XCTAssertEqual(library.folders[0].items, ["1", "2"])
        library.prune(plexKeys: ["1"], server: "home")
        XCTAssertEqual(library.folders[0].items, ["1"], "deleted on the same server")
        // Saved data from before the server was stored still reads.
        let old = try JSONDecoder().decode(SmartLibrary.self, from: Data(#"{"playlists":[],"folders":[]}"#.utf8))
        XCTAssertNil(old.lastLoad)
    }

    // MARK: speed

    func testFiftyThousandSongsAreFastEnough() {
        let tracks = FakeLibrary.big(count: 50_000).tracks
        let playlist = list([.text(.title, .contains, "song"), .text(.artist, .containsNot, "zzz"),
                             .number(.year, .atLeast(1990)), .notPlayedWithin(days: 30)], order: .title, limit: 500)
        let start = Date()
        let found = keys(playlist, tracks)
        let took = Date().timeIntervalSince(start)
        XCTAssertEqual(found.count, 500)
        // A Debug build on a busy CI Mac; a Release build on a phone is many times faster.
        XCTAssertLessThan(took, 5, "took \(took) s")
    }
}
