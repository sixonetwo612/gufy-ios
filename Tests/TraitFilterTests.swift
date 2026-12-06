import XCTest
@testable import GufyPlayer

// Search by tempo, key and mood: the pure matching, the camelot list and the small detail line.
final class TraitFilterTests: XCTestCase {
    // 124 bpm, A minor (8A), loud: mood Intense, tempo band Fast.
    private let intense = SongTraits(bpm: 124.4, key: 21, level: 0.3, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: -9.5)
    // 85 bpm, C major (8B), lufs -20 (energy 0.4167): mood Chill, tempo band Slow.
    private let chill = SongTraits(bpm: 85, key: 0, level: 0.1, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: -20)
    // No tempo, no key, quiet: mood Calm.
    private let calm = SongTraits(bpm: nil, key: nil, level: 0.04, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: -28)

    func testMoodsOfTheSampleSongs() {
        XCTAssertEqual(Mood.of(intense), .intense)
        XCTAssertEqual(Mood.of(chill), .chill)
        XCTAssertEqual(Mood.of(calm), .calm)
    }

    func testNoChipPassesEverything() {
        XCTAssertTrue(TraitFilter.matches(nil, tempo: nil, key: nil, fitsKey: nil, mood: nil))
        XCTAssertTrue(TraitFilter.matches(intense, tempo: nil, key: nil, fitsKey: nil, mood: nil))
    }

    func testSongWithoutTraitsNeverMatchesAChip() {
        XCTAssertFalse(TraitFilter.matches(nil, tempo: .fast, key: nil, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(nil, tempo: nil, key: 3, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(nil, tempo: nil, key: nil, fitsKey: 3, mood: nil))
        XCTAssertFalse(TraitFilter.matches(nil, tempo: nil, key: nil, fitsKey: nil, mood: .calm))
    }

    func testTempoChip() {
        XCTAssertTrue(TraitFilter.matches(intense, tempo: .fast, key: nil, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(intense, tempo: .slow, key: nil, fitsKey: nil, mood: nil))
        XCTAssertTrue(TraitFilter.matches(chill, tempo: .slow, key: nil, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(calm, tempo: .slow, key: nil, fitsKey: nil, mood: nil))   // unknown tempo is in no band
    }

    func testExactKeyChip() {
        XCTAssertTrue(TraitFilter.matches(intense, tempo: nil, key: 21, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(intense, tempo: nil, key: 9, fitsKey: nil, mood: nil))
        XCTAssertFalse(TraitFilter.matches(calm, tempo: nil, key: 0, fitsKey: nil, mood: nil))
    }

    func testFitsNowPlayingChip() {
        // Playing C major: C major (same key) and A minor (its relative) fit; an unknown key does not.
        XCTAssertTrue(TraitFilter.matches(chill, tempo: nil, key: nil, fitsKey: 0, mood: nil))
        XCTAssertTrue(TraitFilter.matches(intense, tempo: nil, key: nil, fitsKey: 0, mood: nil))
        XCTAssertFalse(TraitFilter.matches(calm, tempo: nil, key: nil, fitsKey: 0, mood: nil))
        // Playing G major: C major is a fifth away (fits), A minor is not.
        XCTAssertTrue(TraitFilter.matches(chill, tempo: nil, key: nil, fitsKey: 7, mood: nil))
        XCTAssertFalse(TraitFilter.matches(intense, tempo: nil, key: nil, fitsKey: 7, mood: nil))
    }

    func testMoodChipAndChipsTogether() {
        XCTAssertTrue(TraitFilter.matches(intense, tempo: nil, key: nil, fitsKey: nil, mood: .intense))
        XCTAssertFalse(TraitFilter.matches(intense, tempo: nil, key: nil, fitsKey: nil, mood: .chill))
        XCTAssertTrue(TraitFilter.matches(intense, tempo: .fast, key: 21, fitsKey: nil, mood: .intense))
        XCTAssertFalse(TraitFilter.matches(intense, tempo: .fast, key: 21, fitsKey: nil, mood: .calm))
    }

    func testCamelotKeysAreInWheelOrder() {
        let keys = TraitFilter.camelotKeys
        XCTAssertEqual(Set(keys).count, 24)
        XCTAssertEqual(keys.prefix(4).map { SongTraits.camelot(key: $0) }, ["1A", "1B", "2A", "2B"])
        XCTAssertEqual(keys.suffix(2).map { SongTraits.camelot(key: $0) }, ["12A", "12B"])
    }

    func testDetailLine() {
        XCTAssertEqual(TraitFilter.detailLine(intense), "8A \u{00B7} 124 BPM \u{00B7} Intense")
        XCTAssertEqual(TraitFilter.detailLine(chill), "8B \u{00B7} 85 BPM \u{00B7} Chill")
        XCTAssertEqual(TraitFilter.detailLine(calm), "Calm")
    }

    func testSelectSortsByTitleCapsAndCounts() {
        let tracks = Array(FakeLibrary.make().tracks.prefix(6))
        let items: [(track: Track, traits: SongTraits?)] = tracks.map { (track: $0, traits: chill) }
        let all = TraitFilter.select(items, text: "", tempo: .slow, key: nil, fitsKey: nil, mood: nil)
        let expected = tracks.sorted {
            let (a, b) = (LibraryIndex.fold($0.title), LibraryIndex.fold($1.title))
            return a != b ? a < b : $0.key < $1.key
        }.map { $0.key }
        XCTAssertEqual(all.tracks.map { $0.key }, expected)
        XCTAssertEqual(all.total, 6)

        let capped = TraitFilter.select(items, text: "", tempo: .slow, key: nil, fitsKey: nil, mood: nil, limit: 4)
        XCTAssertEqual(capped.tracks.map { $0.key }, Array(expected.prefix(4)))
        XCTAssertEqual(capped.total, 6)
    }

    func testSelectLeavesOutSongsWithoutTraitsAndAppliesText() {
        let tracks = Array(FakeLibrary.make().tracks.prefix(4))
        let items: [(track: Track, traits: SongTraits?)] = [
            (track: tracks[0], traits: chill), (track: tracks[1], traits: nil),
            (track: tracks[2], traits: chill), (track: tracks[3], traits: intense),
        ]
        let slow = TraitFilter.select(items, text: "", tempo: .slow, key: nil, fitsKey: nil, mood: nil)
        XCTAssertEqual(Set(slow.tracks.map { $0.key }), [tracks[0].key, tracks[2].key])

        let word = String(tracks[2].title.prefix(5)).uppercased()
        let byText = TraitFilter.select(items, text: word, tempo: .slow, key: nil, fitsKey: nil, mood: nil)
        XCTAssertTrue(byText.tracks.contains { $0.key == tracks[2].key })
        XCTAssertFalse(byText.tracks.contains { $0.key == tracks[1].key })
    }
}
