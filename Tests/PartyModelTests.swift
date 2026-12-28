import XCTest
@testable import GufyPlayer

// PartyModel with the in-memory fake party server (ABC234: 4 songs worth 3, 2, 2 and 1 votes, so the party order is ids 1, 2, 3, 4),
// the fake library and a real PlayerModel. No network.
@MainActor
final class PartyModelTests: XCTestCase {
    private var tracks: [Track] = []
    private var fake: FakePartyServer!
    private var player: PlayerModel!
    private var party: PartyModel!

    override func setUp() async throws {
        let app = AppModel(arguments: ["-FakePlex"])
        let list = app.index.tracks
        tracks = list
        player = PlayerModel(app: app, listening: ListeningModel(app: app))
        fake = FakePartyServer(library: list)
        party = PartyModel(service: fake, player: player, isFake: true, lookInterval: 0.05, updateEvery: 0.05,
                           tracks: { list }, isSignedIn: { true }, pageBase: { URL(string: "https://example.test") },
                           upload: { _ in true })
        // Something is playing, with two songs of the host's own coming up.
        player.play(tracks: [tracks[10], tracks[11], tracks[12]], from: 0)
    }

    override func tearDown() async throws {
        await party.endParty()
        party.leave()
        player.stopAndEmpty()     // a player left running, or paused with a song in it, can be heard by the sound tests
    }

    private func upcomingKeys() -> [String] { player.queue.upcoming.map { $0.track.key } }

    // The key of the party song with this party id (the fake takes the first 4 songs of the library).
    private func key(_ partyID: Int) -> String { tracks[partyID - 1].key }

    func testStartingAPartyPutsTheFourSongsFirstInVoteOrder() async {
        await party.startParty()
        XCTAssertTrue(party.isHosting)
        XCTAssertEqual(party.code, "ABC234")
        XCTAssertEqual(upcomingKeys(), [key(1), key(2), key(3), key(4), tracks[11].key, tracks[12].key])
    }

    func testAVoteChangeReordersWithOneCall() async {
        await party.startParty()
        let before = player.reorderCount
        await fake.addVotes(id: 4, by: ["mia", "leo", "sam"])      // id 4 now has 4 votes: first
        await party.hostLook()
        XCTAssertEqual(player.reorderCount, before + 1)
        XCTAssertEqual(upcomingKeys(), [key(4), key(1), key(2), key(3), tracks[11].key, tracks[12].key])
        // Nothing changed: no reorder call at all.
        await party.hostLook()
        XCTAssertEqual(player.reorderCount, before + 1)
    }

    func testARemovedSongLeavesTheQueue() async {
        await party.startParty()
        await fake.dropRow(id: 2)
        await party.hostLook()
        XCTAssertEqual(upcomingKeys(), [key(1), key(3), key(4), tracks[11].key, tracks[12].key])
    }

    func testThePlayingPartySongIsReportedPlayedOnce() async {
        await party.startParty()
        player.next()                                   // the first party song plays now
        XCTAssertEqual(player.currentTrack?.key, key(1))
        await party.hostLook()
        await party.hostLook()
        await party.hostLook()
        let played = await fake.playedIDs
        XCTAssertEqual(played, [1])
        XCTAssertEqual(player.currentTrack?.key, key(1))   // the playing song stays
    }

    func testASongSkippedBeforeALookStillCountsAsPlayed() async {
        await party.startParty()
        player.next()                                   // song 1 starts ...
        player.next()                                   // ... and is skipped at once: song 2 plays
        XCTAssertEqual(player.currentTrack?.key, key(2))
        await party.hostLook()
        await party.hostLook()
        let played = await fake.playedIDs
        XCTAssertEqual(played, [1, 2])
    }

    func testAPartySongSwipedOutOfUpNextIsRemovedOnTheServer() async {
        await party.startParty()
        player.removeUpcoming(atOffsets: IndexSet(integer: 0))   // the host swipes song 1 away
        await party.hostLook()
        await party.hostLook()
        let removed = await fake.removedIDs
        XCTAssertEqual(removed, [1])
        XCTAssertEqual(upcomingKeys(), [key(2), key(3), key(4), tracks[11].key, tracks[12].key])
    }

    func testEndingStopsTheLoop() async throws {
        await party.startParty()
        try await Task.sleep(nanoseconds: 300_000_000)
        let running = await fake.lookCount
        XCTAssertGreaterThan(running, 1)
        await party.endParty()
        XCTAssertFalse(party.isHosting)
        try await Task.sleep(nanoseconds: 100_000_000)     // a look already under way may finish
        let atEnd = await fake.lookCount
        try await Task.sleep(nanoseconds: 300_000_000)
        let later = await fake.lookCount
        XCTAssertEqual(atEnd, later)
        let ended = await fake.endCount
        XCTAssertEqual(ended, 1)
    }

    func testAGuestJoinsAndVotes() async {
        let joined = await party.join(typed: " abc234 ")
        XCTAssertTrue(joined)
        XCTAssertEqual(party.role, .guest)
        guard let song = party.view?.items.first(where: { $0.id == 4 }) else { return XCTFail("no song 4") }
        XCTAssertEqual(song.votes, 1)
        await party.toggleVote(song)
        XCTAssertEqual(party.view?.items.first(where: { $0.id == 4 })?.votes, 2)
    }

    func testAWrongCodeSaysSo() async {
        let joined = await party.join(typed: "ZZZZZ9")
        XCTAssertFalse(joined)
        XCTAssertEqual(party.role, .none)
        XCTAssertNotNil(party.message)
    }

    func testTheGuestLimitShowsOneLine() async {
        _ = await party.join(typed: "ABC234")
        // The guest may have 3 open songs; add 4 different ones.
        for song in tracks.dropFirst(4).prefix(4) {
            await party.add(LibrarySongWire(key: song.key, title: song.title))
        }
        XCTAssertEqual(party.message, "You can add 3 songs at a time")
    }

    func testAKickedGuestLeavesWithAMessage() async {
        _ = await party.join(typed: "ABC234")
        await fake.kickGuestSelf()
        await party.guestLook()
        XCTAssertEqual(party.role, .none)
        XCTAssertNil(party.code)
        XCTAssertEqual(party.message, "You were removed from this party.")
    }

    func testALateAnswerFromAnEndedPartyDoesNotEndTheNewOne() async throws {
        party.lookInterval = 100                       // no loop looks in this test
        await party.startParty()
        await fake.stallNextView(seconds: 0.3)         // the next look comes back late, saying "gone"
        let late = Task { await party.hostLook() }
        try await Task.sleep(nanoseconds: 50_000_000)
        await party.endParty()
        await fake.useCodeOnNextStart("XYZ789")
        await party.startParty()
        await late.value
        XCTAssertTrue(party.isHosting)
        XCTAssertEqual(party.code, "XYZ789")
        XCTAssertNil(party.message)
    }

    func testAFullQueueSaysSoToTheHost() async {
        await party.startParty()
        await fake.fillQueue()
        let song = tracks[20]
        await party.add(LibrarySongWire(key: song.key, title: song.title))
        XCTAssertEqual(party.message, "The party queue is full.")
    }
}
