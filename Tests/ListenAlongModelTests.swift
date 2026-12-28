import XCTest
@testable import GufyPlayer

// A together server that answers from a list (the last answer repeats). Nothing else is used by Listen along's listener.
actor ScriptedTogether: ListenAlongService {
    private var answers: [TogetherSeen?] = []
    private(set) var looks = 0
    private(set) var reacted: [Reaction] = []

    func script(_ list: [TogetherSeen?]) { answers = list; looks = 0 }

    func togetherLook(code: String, since: Int) async throws -> TogetherSeen? {
        let at = min(looks, answers.count - 1)
        looks += 1
        return answers[at]
    }
    func togetherReact(code: String, reaction: Reaction) async throws { reacted.append(reaction) }

    func togetherStart() async throws -> TogetherSession { TogetherSession(code: "ABC234", hostName: "me") }
    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {}
    func togetherEnd(code: String) async throws {}
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView { throw GufyError.server(501) }
    func partyView(code: String) async throws -> PartyView? { nil }
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] { [] }
    func partyAdd(code: String, key: String) async throws -> PartyItem { throw GufyError.server(501) }
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem { throw GufyError.server(501) }
    func partyRemove(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyPlayed(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyKick(code: String, name: String) async throws -> PartyView { throw GufyError.server(501) }
}

private func partySong(_ track: Track) -> PartySong {
    PartySong(title: track.title, artist: track.artist, album: track.album, durationMs: track.durationMs)
}

private func seenState(song: PartySong?, playing: Bool = true, hostName: String = "ana", positionMs: Int = 30_000,
                       atMs: Int64 = 100_000, serverMs: Int64 = 0, messages: [TogetherLine] = [], hosting: Bool = false) -> TogetherSeen {
    TogetherSeen(code: "ABC234", hostName: hostName, song: song, positionMs: positionMs, playing: playing, atMs: atMs,
                 version: 1, serverMs: serverMs, members: [hostName, "me"], hosting: hosting, messages: messages)
}

// The model with a real PlayerModel and the fake library, answered by a scripted server.
@MainActor
final class ListenAlongModelTests: XCTestCase {
    private var tracks: [Track] = []
    private var server: ScriptedTogether!
    private var player: PlayerModel!
    private var model: ListenAlongModel!

    override func setUp() async throws {
        let app = AppModel(arguments: ["-FakePlex"])
        let list = app.index.tracks
        tracks = list
        player = PlayerModel(app: app, listening: ListeningModel(app: app))
        let party = PartyModel(service: FakePartyServer(library: list), player: player, isFake: true,
                               tracks: { list }, isSignedIn: { true }, pageBase: { nil }, upload: { _ in true })
        server = ScriptedTogether()
        model = ListenAlongModel(service: server, player: player, party: party, isFake: true,
                                 tracks: { list }, isSignedIn: { true }, myName: { "me" })
        model.listenEvery = 1000      // the tests call the tick themselves
    }

    override func tearDown() async throws {
        model.leave()
        player.stopAndEmpty()     // a player left running, or paused with a song in it, can be heard by the sound tests
    }

    // A song whose title no other song has, so the match is certain.
    private func uniqueTrack() -> Track {
        tracks.first { one in tracks.filter { $0.title == one.title }.count == 1 } ?? tracks[0]
    }

    private func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func react(_ id: Int, from: String, _ reaction: Reaction, at: Int64) -> TogetherLine {
        TogetherLine(id: id, from: from, kind: "react", text: reaction.rawValue, song: nil, atMs: at)
    }

    func testSongChangePlaysTheMatchedTrack() async {
        let wanted = uniqueTrack()
        await server.script([seenState(song: partySong(wanted), serverMs: nowMs())])
        let joined = await model.join(code: "abc234")
        XCTAssertTrue(joined)
        XCTAssertEqual(model.role, .listener)
        XCTAssertEqual(model.code, "ABC234")
        XCTAssertEqual(player.currentTrack?.key, wanted.key)
        XCTAssertEqual(model.hostName, "ana")
    }

    func testASongNotInTheLibraryIsSaidAndNothingPlays() async {
        let song = PartySong(title: "Zzz Not A Real Song", artist: "Nobody", album: "", durationMs: 1000)
        await server.script([seenState(song: song, serverMs: nowMs())])
        _ = await model.join(code: "ABC234")
        XCTAssertEqual(model.message, "Not in your library: Zzz Not A Real Song")
        XCTAssertTrue(model.missing)
        XCTAssertNil(player.currentTrack)
    }

    func testAGoneSessionEndsListening() async {
        await server.script([seenState(song: partySong(uniqueTrack()), serverMs: nowMs()), nil])
        _ = await model.join(code: "ABC234")
        XCTAssertEqual(model.role, .listener)
        await model.listenTick()
        XCTAssertEqual(model.role, .none)
        XCTAssertNil(model.code)
        XCTAssertEqual(model.message, "The session ended")
    }

    func testReactionsAreShownOnceAcrossTicks() async {
        let now = nowMs()
        let lines = [react(5, from: "ana", .fire, at: now - 500), react(6, from: "Me", .love, at: now - 400),
                     react(7, from: "ana", .wow, at: now - 60_000)]
        await server.script([seenState(song: partySong(uniqueTrack()), serverMs: now, messages: lines)])
        _ = await model.join(code: "ABC234")
        // Mine (any case) and the old one are left out.
        XCTAssertEqual(model.incoming.map(\.id), [5])
        await model.listenTick()
        await model.listenTick()
        XCTAssertEqual(model.incoming.map(\.id), [5])
        model.consume(id: 5)
        XCTAssertTrue(model.incoming.isEmpty)
        await model.listenTick()
        XCTAssertTrue(model.incoming.isEmpty)
    }

    func testAnotherSongStartedByTheUserStopsFollowing() async {
        await server.script([seenState(song: partySong(uniqueTrack()), serverMs: nowMs())])
        _ = await model.join(code: "ABC234")
        let other = tracks.first { $0.key != player.currentTrack?.key }!
        player.play(tracks: [other], from: 0, shuffle: false)
        await model.listenTick()
        XCTAssertEqual(model.role, .none)
        XCTAssertEqual(model.message, "Stopped listening along")
    }

    // The host plays at 0.8x, the listener's own setting is 1.25x: 0.8x while following, the setting is never written.
    func testTheHostsSpeedIsUsedOnlyWhileFollowing() async {
        let saved = UserDefaults.standard.object(forKey: PlaybackSpeed.key)
        defer { UserDefaults.standard.set(saved, forKey: PlaybackSpeed.key) }
        UserDefaults.standard.set(1.25, forKey: PlaybackSpeed.key)
        let song = partySong(uniqueTrack())
        let start = nowMs() - 20_000
        for startsOwnSong in [false, true] {
            await server.script((0..<3).map { k in
                seenState(song: song, positionMs: k * 8_000, atMs: start + Int64(k) * 10_000, serverMs: nowMs())
            })
            _ = await model.join(code: "ABC234")
            XCTAssertEqual(player.speed, 1.0)        // unknown yet
            await model.listenTick()
            await model.listenTick()
            XCTAssertEqual(player.speed, 0.8)
            XCTAssertEqual(PlaybackSpeed.chosen(), 1.25)
            if startsOwnSong {
                let other = tracks.first { $0.key != player.currentTrack?.key }!
                player.play(tracks: [other], from: 0, shuffle: false)
                try? await Task.sleep(nanoseconds: 200_000_000)
                XCTAssertEqual(model.role, .none)
            } else {
                model.leave()
            }
            XCTAssertNil(player.followedSpeed)
            XCTAssertEqual(player.speed, 1.25)
        }
    }

    func testOwnSessionCannotBeJoined() async {
        await server.script([seenState(song: nil, hosting: true)])
        let joined = await model.join(code: "ABC234")
        XCTAssertFalse(joined)
        XCTAssertEqual(model.role, .none)
    }

    func testOwnReactionShowsAtOnceAndIsSent() async {
        await server.script([seenState(song: nil, serverMs: nowMs())])
        _ = await model.join(code: "ABC234")
        model.react(.clap)
        XCTAssertEqual(model.incoming.count, 1)
        XCTAssertEqual(model.incoming.first?.reaction, .clap)
        XCTAssertEqual(model.incoming.first?.mine, true)
        try? await Task.sleep(nanoseconds: 200_000_000)
        let sent = await server.reacted
        XCTAssertEqual(sent, [.clap])
    }
}

// The listener's decisions (pure: no player, no clock).
final class ListenAlongDecideTests: XCTestCase {
    private let track = Track(key: "k1", title: "Song", artist: "Band", album: "LP", durationMs: 200_000)
    private var song: PartySong { PartySong(title: "Song", artist: "Band", album: "LP", durationMs: 200_000) }
    // Host at 30 s at server time 100_000, clock 48_900 ahead: at phone time 51_600 the host is at 30.5 s.
    private let offset: Int64 = 48_900
    private let now: Int64 = 51_600

    private func seen(playing: Bool = true, song: PartySong?) -> TogetherSeen {
        seenState(song: song, playing: playing)
    }

    private func settled(missing: Bool = false, firstSeek: Bool = false, lastSeek: Int64? = nil) -> ListenState {
        ListenState(song: song, track: missing ? nil : track, missing: missing, firstSeekPending: firstSeek, lastSeekMs: lastSeek)
    }

    private func phone(playing: Bool = true, elapsed: Double = 30.5, starting: Bool = false) -> PhoneNow {
        PhoneNow(playing: playing, elapsed: elapsed, starting: starting, nowMs: now)
    }

    func testHostPausedPausesThePhone() {
        let out = ListenAlongModel.decide(seen: seen(playing: false, song: song), state: settled(), matched: nil,
                                          phone: phone(playing: true, elapsed: 30.0), offsetMs: offset)
        XCTAssertEqual(out.actions, [.pause])
    }

    func testHostPlayingResumesAPausedPhone() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: settled(), matched: nil,
                                          phone: phone(playing: false), offsetMs: offset)
        XCTAssertEqual(out.actions, [.resume])
    }

    func testNewSongStartsTheMatchedTrack() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: ListenState(), matched: track,
                                          phone: phone(), offsetMs: offset)
        XCTAssertEqual(out.actions, [.say(nil), .play(track)])
        XCTAssertEqual(out.state.track, track)
        XCTAssertTrue(out.state.firstSeekPending)
        XCTAssertFalse(out.state.missing)
    }

    func testSongNotInLibraryPausesAndWaits() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: ListenState(), matched: nil,
                                          phone: phone(), offsetMs: offset)
        XCTAssertEqual(out.actions, [.pause, .say("Not in your library: Song")])
        XCTAssertTrue(out.state.missing)
        // The next tick with the same song does nothing.
        let again = ListenAlongModel.decide(seen: seen(song: song), state: out.state, matched: nil,
                                            phone: phone(playing: false), offsetMs: offset)
        XCTAssertEqual(again.actions, [])
    }

    func testHostPlayingNothing() {
        let out = ListenAlongModel.decide(seen: seen(song: nil), state: settled(), matched: nil,
                                          phone: phone(playing: false), offsetMs: offset)
        XCTAssertEqual(out.actions, [.say("ana is not playing anything")])
        XCTAssertNil(out.state.song)
    }

    func testFirstSeekGoesToHostPlusLead() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: settled(firstSeek: true), matched: nil,
                                          phone: phone(elapsed: 0), offsetMs: offset)
        XCTAssertEqual(out.actions.count, 1)
        if case .seek(let to) = out.actions[0] { XCTAssertEqual(to, 30.65, accuracy: 1e-6) } else { XCTFail("no seek") }
        XCTAssertFalse(out.state.firstSeekPending)
        XCTAssertEqual(out.state.lastSeekMs, now)
    }

    func testFirstSeekIsSkippedWhenAlreadyClose() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: settled(firstSeek: true), matched: nil,
                                          phone: phone(elapsed: 30.2), offsetMs: offset)
        XCTAssertEqual(out.actions, [])
        XCTAssertFalse(out.state.firstSeekPending)
    }

    func testSeeksAreSpacedOut() {
        // 5 s off, but the last seek was 3 s ago: wait. 10 s ago: seek.
        let soon = ListenAlongModel.decide(seen: seen(song: song), state: settled(lastSeek: now - 3000), matched: nil,
                                           phone: phone(elapsed: 25.5), offsetMs: offset)
        XCTAssertEqual(soon.actions, [])
        let later = ListenAlongModel.decide(seen: seen(song: song), state: settled(lastSeek: now - 10_000), matched: nil,
                                            phone: phone(elapsed: 25.5), offsetMs: offset)
        XCTAssertEqual(later.actions.count, 1)
        XCTAssertEqual(later.state.lastSeekMs, now)
    }

    func testNeverSeeksPastTheEnd() {
        let shortTrack = Track(key: "k1", title: "Song", artist: "Band", album: "LP", durationMs: 31_000)
        let state = ListenState(song: song, track: shortTrack, missing: false, firstSeekPending: true, lastSeekMs: nil)
        let out = ListenAlongModel.decide(seen: seen(song: song), state: state, matched: nil,
                                          phone: phone(elapsed: 0), offsetMs: offset)
        XCTAssertEqual(out.actions, [.seek(30.0)])
    }

    func testNothingHappensWhileTheSongIsStarting() {
        let out = ListenAlongModel.decide(seen: seen(song: song), state: settled(firstSeek: true), matched: nil,
                                          phone: phone(playing: false, elapsed: 0, starting: true), offsetMs: offset)
        XCTAssertEqual(out.actions, [])
        XCTAssertTrue(out.state.firstSeekPending)
    }

    // One answer after another, as the model does it.
    private func step(_ state: inout ListenState, _ seen: TogetherSeen, matched: Track? = nil,
                      _ phone: PhoneNow) -> [ListenAction] {
        let out = ListenAlongModel.decide(seen: seen, state: state, matched: matched, phone: phone, offsetMs: offset)
        state = out.state
        return out.actions
    }

    func testTheListenersOwnPauseIsKeptUntilTheyPressPlay() {
        var state = settled()
        XCTAssertEqual(step(&state, seen(song: song), phone()), [])
        XCTAssertEqual(step(&state, seen(song: song), phone(playing: false)), [.say("Paused. Press play to catch up with ana")])
        // The host pausing and playing again, or stopping, does not start the music.
        XCTAssertEqual(step(&state, seen(song: song), phone(playing: false)), [])
        XCTAssertEqual(step(&state, seen(playing: false, song: song), phone(playing: false)), [])
        XCTAssertEqual(step(&state, seen(song: nil), phone(playing: false)), [])
        XCTAssertEqual(step(&state, seen(song: song), phone(playing: false)), [])
        // Play: jump to where the host is now.
        let actions = step(&state, seen(song: song), phone(elapsed: 12))
        XCTAssertEqual(actions.count, 2)
        XCTAssertEqual(actions.first, .say(nil))
        if case .seek(let to)? = actions.last { XCTAssertEqual(to, 30.65, accuracy: 1e-6) } else { XCTFail("no seek") }
        XCTAssertFalse(state.held)
        XCTAssertEqual(step(&state, seen(song: song), phone()), [])
    }

    func testPlayAfterAPauseGoesToTheHostsNewSong() {
        let other = Track(key: "k2", title: "Other", artist: "Band", album: "LP", durationMs: 180_000)
        let otherSong = PartySong(title: "Other", artist: "Band", album: "LP", durationMs: 180_000)
        var state = settled()
        _ = step(&state, seen(song: song), phone())
        _ = step(&state, seen(song: song), phone(playing: false))
        XCTAssertEqual(step(&state, seen(song: otherSong), matched: other, phone(playing: false)), [])
        XCTAssertEqual(step(&state, seen(song: otherSong), matched: other, phone()), [.say(nil), .say(nil), .play(other)])
        XCTAssertEqual(state.track, other)
        // The new song still loading is not taken for a pause.
        XCTAssertEqual(step(&state, seen(song: otherSong), phone(playing: false, elapsed: 0, starting: true)), [])
        XCTAssertFalse(state.held)
    }

    func testAPauseFromTheHostIsNotTheListenersOwn() {
        var state = settled()
        _ = step(&state, seen(song: song), phone(elapsed: 30))
        XCTAssertEqual(step(&state, seen(playing: false, song: song), phone(elapsed: 30)), [.pause])
        XCTAssertEqual(step(&state, seen(playing: false, song: song), phone(playing: false, elapsed: 30)), [])
        XCTAssertEqual(step(&state, seen(song: song), phone(playing: false)), [.resume])
        XCTAssertFalse(state.held)
    }

    func testOurCopyRunningOutFirstIsNotAPause() {
        var state = settled()
        _ = step(&state, seen(song: song), phone(elapsed: 197))
        // Whether the player then says the end or 0.
        for elapsed in [200.0, 0] {
            var after = state
            _ = step(&after, seen(song: song), phone(playing: false, elapsed: elapsed))
            XCTAssertFalse(after.held)
        }
    }
}
