import XCTest
@testable import GufyPlayer

// PlayerModel.setUpcomingOrder / applyUpcomingOrder (one reorder of "next up"), with the demo library and no network.
@MainActor
final class UpcomingOrderTests: XCTestCase {
    private var tracks: [Track] = []
    private var player: PlayerModel!

    override func setUp() async throws {
        let app = AppModel(arguments: ["-FakePlex"])
        tracks = app.index.tracks
        player = PlayerModel(app: app, listening: ListeningModel(app: app))
        // Song 0 plays; songs 1 to 5 are next up.
        player.play(tracks: Array(tracks[0..<6]), from: 0)
    }

    override func tearDown() async throws {
        player.stopAndEmpty()     // a player left running, or paused with a song in it, can be heard by the sound tests
    }

    private func upcomingKeys() -> [String] { player.queue.upcoming.map { $0.track.key } }
    private func upcomingIDs() -> [Int] { player.queue.upcoming.map { $0.id } }

    func testUndoSkipGoesBackOnlyFromTheSongItLandedOn() throws {
        player.next()
        let landed = try XCTUnwrap(player.queue.current?.id)
        XCTAssertEqual(player.queue.current?.track.key, tracks[1].key)
        player.next()
        player.undoSkip(landed: landed)          // moved on since: left alone
        XCTAssertEqual(player.queue.current?.track.key, tracks[2].key)
        player.undoSkip(landed: try XCTUnwrap(player.queue.current?.id))
        XCTAssertEqual(player.queue.current?.track.key, tracks[1].key)
        XCTAssertEqual(upcomingKeys().first, tracks[2].key)
    }

    func testSetUpcomingOrderReordersInOneStep() {
        let before = player.reorderCount
        XCTAssertTrue(player.setUpcomingOrder([4, 3, 2, 1, 0]))
        XCTAssertEqual(player.reorderCount, before + 1)
        XCTAssertEqual(upcomingKeys(), [tracks[5], tracks[4], tracks[3], tracks[2], tracks[1]].map { $0.key })
    }

    func testTheCurrentSongStaysAndTheNextSongChanges() {
        let playing = player.queue.current?.id
        XCTAssertEqual(player.queue.upcoming.first?.track.key, tracks[1].key)
        XCTAssertTrue(player.setUpcomingOrder([2, 0, 1, 3, 4]))
        XCTAssertEqual(player.queue.current?.id, playing)
        XCTAssertEqual(player.currentTrack?.key, tracks[0].key)
        XCTAssertEqual(player.queue.upcoming.first?.track.key, tracks[3].key)
    }

    func testABadOrDoNothingOrderChangesNothing() {
        let before = player.reorderCount
        let keys = upcomingKeys()
        XCTAssertFalse(player.setUpcomingOrder([0, 1, 2, 3, 4]))   // same order
        XCTAssertFalse(player.setUpcomingOrder([0, 1, 2]))         // not every place
        XCTAssertFalse(player.setUpcomingOrder([0, 0, 1, 2, 3]))   // a place twice
        XCTAssertEqual(player.reorderCount, before)
        XCTAssertEqual(upcomingKeys(), keys)
    }

    func testApplyUpcomingOrderUndoesAReorderWithOneCall() {
        let oldIDs = upcomingIDs()
        XCTAssertTrue(player.setUpcomingOrder([4, 3, 2, 1, 0]))
        let before = player.reorderCount
        player.applyUpcomingOrder(oldIDs)
        XCTAssertEqual(player.reorderCount, before + 1)
        XCTAssertEqual(upcomingIDs(), oldIDs)
    }

    func testApplyUpcomingOrderSkipsMissingIdsAndKeepsUnnamedSongsAfter() {
        let ids = upcomingIDs()
        // Name only the 4th and 2nd songs (plus an id that is not in the queue): they go first, the rest follow in their order.
        player.applyUpcomingOrder([ids[3], -99, ids[1]])
        XCTAssertEqual(upcomingIDs(), [ids[3], ids[1], ids[0], ids[2], ids[4]])
    }

    func testTheNextSongChangeDropsAnyLinedUpBlend() {
        // Nothing is lined up in the demo library; a reorder must leave it that way (no blend for the old next song).
        XCTAssertFalse(player.blendIsLinedUp)
        XCTAssertTrue(player.setUpcomingOrder([1, 0, 2, 3, 4]))
        XCTAssertFalse(player.blendIsLinedUp)
    }
}
