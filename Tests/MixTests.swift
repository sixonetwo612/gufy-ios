import XCTest
@testable import GufyPlayer

final class MixTests: XCTestCase {
    private let now = 1_000_000_000
    private let day = 86_400

    private func song(_ key: String, artist: String = "A", plays: Int? = nil, rating: Double? = nil,
                      added: Int = 0) -> Track {
        Track(key: key, title: key, artist: artist, addedAt: added, viewCount: plays, userRating: rating)
    }

    func testUsageSplitsRecentOldAndArchive() {
        let records = [
            PlayRecord(time: now - 2 * day, track: "a", album: "x", artist: "A", seconds: 100),
            PlayRecord(time: now - 40 * day, track: "a", album: "x", artist: "A", seconds: 100),
            PlayRecord(time: now - 120 * day, track: "a", album: "x", artist: "A", seconds: 100),
        ]
        var archive = HistoryArchive()
        archive.rows = [HistoryArchive.Row(track: "a", album: "x", artist: "A", plays: 5, seconds: 0)]
        let usage = MixMath.usage(records: records, archive: archive, now: now)
        XCTAssertEqual(usage["a"], TrackUsage(last30: 1, old: 6, total: 8, lastPlayed: now - 2 * day))
    }

    func testOnRepeatNeedsTwoRecentPlaysAndSortsByThem() {
        let tracks = [song("a"), song("b"), song("c"), song("d")]
        let usage = [
            "a": TrackUsage(last30: 5, old: 0, total: 9, lastPlayed: now),
            "b": TrackUsage(last30: 5, old: 0, total: 7, lastPlayed: now),
            "c": TrackUsage(last30: 1, old: 0, total: 1, lastPlayed: now),
        ]
        XCTAssertEqual(MixMath.onRepeat(tracks: tracks, usage: usage), ["a", "b"])
    }

    func testRediscoverIsOldFavouritesNotPlayedSince() {
        let tracks = [song("a"), song("b"), song("c"), song("d")]
        let usage = [
            "a": TrackUsage(last30: 0, old: 4, total: 4, lastPlayed: now - 100 * day),   // yes
            "b": TrackUsage(last30: 1, old: 4, total: 5, lastPlayed: now - 10 * day),    // played lately
            "c": TrackUsage(last30: 0, old: 2, total: 2, lastPlayed: now - 100 * day),   // not enough plays
            "d": TrackUsage(last30: 0, old: 9, total: 9, lastPlayed: now - 200 * day),   // yes, more plays
        ]
        XCTAssertEqual(MixMath.rediscover(tracks: tracks, usage: usage, now: now), ["d", "a"])
    }

    func testDeepCutsTakeTurnsAcrossTopArtists() {
        let tracks = [
            song("x1", artist: "X", plays: 20), song("x2", artist: "X", plays: 1), song("x3", artist: "X", plays: 2),
            song("y1", artist: "Y", plays: 10), song("y2", artist: "Y", plays: 0),
            song("z1", artist: "Z", plays: 0),     // an artist nobody plays is not a top artist
        ]
        // X: 23 plays, mean 7.67, rare = x2, x3.  Y: 10 plays, mean 5, rare = y2.
        XCTAssertEqual(MixMath.deepCuts(tracks: tracks, usage: [:]), ["x2", "y2", "x3"])
    }

    func testLikedUsesAppLikesFirstThenPlexRating() {
        let tracks = [
            song("l1", rating: 10, added: 5), song("l2", added: 9), song("l3", rating: 10, added: 7),
            song("l4", rating: 8, added: 8),
        ]
        let likes = ["l2": true, "l3": false]
        XCTAssertEqual(MixMath.liked(tracks: tracks, likes: likes), ["l2", "l1"])
    }

    func testBuildDropsSmallMixesButKeepsASingleLikedSong() {
        let tracks = [song("a", rating: 10)]
        let mixes = MixMath.build(tracks: tracks, usage: [:], likes: [:], now: now)
        XCTAssertEqual(mixes.map(\.id), ["liked"])
        XCTAssertEqual(MixMath.build(tracks: [song("b")], usage: [:], likes: [:], now: now), [])
    }

    func testRebuildSchedule() {
        XCTAssertTrue(MixSchedule.shouldRebuild(builtAt: nil, mixCount: 4, now: now))
        XCTAssertFalse(MixSchedule.shouldRebuild(builtAt: now - 3_600, mixCount: 4, now: now))
        XCTAssertTrue(MixSchedule.shouldRebuild(builtAt: now - 86_400, mixCount: 4, now: now))
        XCTAssertFalse(MixSchedule.shouldRebuild(builtAt: now - 1_800, mixCount: 0, now: now))
        XCTAssertTrue(MixSchedule.shouldRebuild(builtAt: now - 3_600, mixCount: 0, now: now))
    }
}
