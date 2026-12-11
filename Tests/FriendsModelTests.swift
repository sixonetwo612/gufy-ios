import XCTest
@testable import GufyPlayer

// Batch 9c (B1): the merge order of the friends list.
final class FriendsModelTests: XCTestCase {
    func testPlayingFirstThenNameCaseBlind() {
        let song = FriendPlaying(title: "T", artist: "A", album: nil, startedAt: nil, duration: nil)
        let rows = FriendsModel.merge(
            names: [FriendName(username: "bo"), FriendName(username: "Cy"), FriendName(username: "ana"), FriendName(username: "Dee")],
            playing: ["cy": song])
        XCTAssertEqual(rows.map { $0.username }, ["Cy", "ana", "bo", "Dee"])
    }

    func testPlayingFromTrackClipsAndSkipsBadDuration() {
        let track = Track(key: "1", title: String(repeating: "x", count: 300), artist: "Band", album: "", durationMs: 500)
        let playing = FriendsModel.playing(from: track, elapsed: 0)
        XCTAssertEqual(playing.title.count, 200)
        XCTAssertNil(playing.album)
        XCTAssertNil(playing.duration)
    }
}
