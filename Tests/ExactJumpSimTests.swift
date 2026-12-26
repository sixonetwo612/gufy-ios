import XCTest
@testable import GufyPlayer

// A jump in a song that began while it was downloading: the finished file gets ready on a spare player and the two swap
// (PlayerModel, "exact jump"). These tests disturb that wait in every way a listener can. `testJumpHold` makes the wait
// long enough to do so.
@MainActor
final class ExactJumpSimTests: XCTestCase {
    private var model: PlayerModel!
    private var app: AppModel!
    private var listening: ListeningModel!
    private var folder: URL!
    private var tracks: [Track] = []
    private var savedGapless: Any?
    private var savedFade: Any?
    private var streamed: Set<String> = []

    override func setUp() async throws {
        savedGapless = UserDefaults.standard.object(forKey: GaplessRules.gaplessKey)
        savedFade = UserDefaults.standard.object(forKey: QuickWinKeys.softFade)
        UserDefaults.standard.set(false, forKey: GaplessRules.gaplessKey)
        UserDefaults.standard.set(0.0, forKey: QuickWinKeys.softFade)
        FakeTone.fullQuality = true
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("exactjump-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        app = AppModel(arguments: ["-FakePlex", "-FakeShortSongs"])
        listening = ListeningModel(app: app)
        model = PlayerModel(app: app, listening: listening)
        tracks = Array(app.index.tracks.prefix(3))
        streamed = []
        let folder = self.folder!
        model.testDownload = { [weak self] track in
            guard let self, self.streamed.insert(track.key).inserted, let file = FakeTone.file(for: track, in: folder) else { return nil }
            let source = PlaybackSource(cacheKey: track.key, fileExtension: "wav", request: URLRequest(url: file), streamURL: file)
            let download = SongDownload(source: source, finalFile: folder.appendingPathComponent("landed-\(UUID().uuidString).wav"))
            download.start(session: .shared)
            return download
        }
        Log.shared.write("SIMTEST begin")
    }

    override func tearDown() async throws {
        model.pause(soft: false)
        FakeTone.fullQuality = false
        restore(savedGapless, GaplessRules.gaplessKey)
        restore(savedFade, QuickWinKeys.softFade)
        try? FileManager.default.removeItem(at: folder)
        for line in logLines() where line.contains("song change") || line.contains("jump") || line.contains("failed") { print("APPLOG " + line) }
    }

    private func restore(_ value: Any?, _ key: String) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }

    private func logLines() -> [String] {
        let lines = Log.shared.readAll().components(separatedBy: "\n")
        guard let begin = lines.lastIndex(where: { $0.contains("SIMTEST begin") }) else { return [] }
        return Array(lines[begin...])
    }

    private func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let begin = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - begin < seconds {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    private var length: Double { Double(model.currentTrack?.durationMs ?? 0) / 1000 }
    private var nextVoice: Int { VoiceShared.shared.pointers.state.pointee.nextToken }

    // Plays the songs (the first one "while it downloads") and waits until it is under way.
    private func startSong() async {
        model.play(tracks: tracks, from: 0)
        let playing = await wait(20) { self.model.elapsed() > 1 && self.model.elapsed() < 10 }
        XCTAssertTrue(playing, "the song did not start")
    }

    private func swapped(_ count: Int = 1) async -> Bool {
        await wait(15) { self.model.jumpReports.count == count && !self.model.jumpIsWaiting }
    }

    private func movesOn(from target: Double) async -> Bool {
        await wait(10) { self.model.elapsed() > target + 0.3 && self.model.elapsed() < target + 6 }
    }

    // The old spot is heard until the new one is there; the bar shows the new one at once.
    func testTheOldSpotPlaysOnUntilTheSwap() async throws {
        model.testJumpHold = 1
        await startSong()
        let before = model.testSound
        model.seek(to: 15)
        XCTAssertTrue(model.jumpIsWaiting)
        XCTAssertEqual(model.elapsed(), 15)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(model.jumpIsWaiting)
        XCTAssertEqual(model.testSound?.item, before?.item)
        XCTAssertGreaterThan(model.testSound?.seconds ?? 0, (before?.seconds ?? 0) + 0.3, "the old spot went quiet")
        XCTAssertTrue(model.isPlaying)
        let done = await swapped()
        XCTAssertTrue(done)
        XCTAssertNotEqual(model.testSound?.item, before?.item)
        let moves = await movesOn(from: 15)
        XCTAssertTrue(moves)
        XCTAssertEqual(model.jumpReports.first?.heard, true)
        XCTAssertEqual(nextVoice, 0)
        // From here on it is a song from its file: the next jump is a plain one.
        model.seek(to: 8)
        XCTAssertFalse(model.jumpIsWaiting)
        let plain = await movesOn(from: 8)
        XCTAssertTrue(plain)
    }

    func testASecondJumpWhileTheFirstOneWaits() async throws {
        model.testJumpHold = 0.5
        await startSong()
        model.seek(to: 15)
        try await Task.sleep(for: .milliseconds(200))
        model.seek(to: 9)
        XCTAssertEqual(model.elapsed(), 9)
        // And again while the spare is being got ready.
        let ready = await wait(10) { self.nextVoice != 0 }
        XCTAssertTrue(ready, "karaoke was not told about the spare's item")
        model.seek(to: 18)
        let done = await swapped()
        XCTAssertTrue(done)
        let moves = await movesOn(from: 18)
        XCTAssertTrue(moves)
        XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, 1, "one swap for all three jumps")
    }

    func testHardPauseDuringTheWait() async throws {
        model.testJumpHold = 0.5
        await startSong()
        model.seek(to: 15)
        model.pause(soft: false)
        XCTAssertEqual(model.elapsed(), 15)
        let done = await swapped()
        XCTAssertTrue(done)
        XCTAssertEqual(model.jumpReports.first?.heard, false)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.elapsed(), 15, accuracy: 0.05)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(model.elapsed(), 15, accuracy: 0.05, "it plays while paused")
        model.play()
        let moves = await movesOn(from: 15)
        XCTAssertTrue(moves)
    }

    func testSoftPauseDuringTheWait() async throws {
        UserDefaults.standard.set(1.0, forKey: QuickWinKeys.softFade)
        await startSong()
        model.testJumpHold = 0.1
        model.seek(to: 15)
        model.pause()
        XCTAssertFalse(model.isPlaying)
        let done = await swapped()
        XCTAssertTrue(done)
        XCTAssertEqual(model.jumpReports.first?.heard, false)
        XCTAssertEqual(model.elapsed(), 15, accuracy: 0.05)
        model.play()
        let moves = await movesOn(from: 15)
        XCTAssertTrue(moves)
    }

    func testPauseAndPlayDuringTheWait() async throws {
        model.testJumpHold = 1
        await startSong()
        model.seek(to: 15)
        model.pause(soft: false)
        try await Task.sleep(for: .milliseconds(200))
        model.play()
        XCTAssertTrue(model.jumpIsWaiting)
        let done = await swapped()
        XCTAssertTrue(done)
        XCTAssertEqual(model.jumpReports.first?.heard, true)
        let moves = await movesOn(from: 15)
        XCTAssertTrue(moves)
    }

    func testSkipDuringTheWait() async throws {
        model.testJumpHold = 1
        await startSong()
        model.seek(to: 15)
        model.next()
        XCTAssertFalse(model.jumpIsWaiting)
        XCTAssertEqual(model.currentTrack?.key, tracks[1].key)
        let started = await wait(20) { self.model.elapsed() > 0.5 && self.model.elapsed() < 8 }
        XCTAssertTrue(started)
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(model.currentTrack?.key, tracks[1].key)
        XCTAssertLessThan(model.elapsed(), 12, "the old jump still happened")
        XCTAssertTrue(model.jumpReports.isEmpty)
        XCTAssertEqual(nextVoice, 0)
    }

    // The old song reaches its end during the wait: the queue must not move on.
    func testTheSongEndsDuringTheWait() async throws {
        await startSong()
        let end = length
        // Near the end without a jump back to the file: let the song itself get there.
        let near = await wait(end + 10) { self.model.elapsed() > end - 1.5 }
        XCTAssertTrue(near)
        XCTAssertEqual(model.currentTrack?.key, tracks[0].key)
        model.testJumpHold = 2.5
        model.seek(to: 5)
        let done = await swapped()
        XCTAssertTrue(done)
        XCTAssertEqual(model.currentTrack?.key, tracks[0].key, "the queue moved on")
        let moves = await movesOn(from: 5)
        XCTAssertTrue(moves)
        XCTAssertGreaterThan(model.jumpReports.first?.silenceMs ?? 0, 300, "the end of the old song is silence and must be counted")
        // And the song after it still follows.
        model.seek(to: end - 2)
        let next = await wait(15) { self.model.currentTrack?.key == self.tracks[1].key && self.model.elapsed() > 0.3 }
        XCTAssertTrue(next, "the next song did not follow")
    }

    // A blend that is lined up is dropped by the jump and lined up again afterwards.
    func testALinedUpBlend() async throws {
        let defaults = UserDefaults(suiteName: "exactjump.sim.tests")!
        defaults.removePersistentDomain(forName: "exactjump.sim.tests")
        let mixer = AutoMixModel(maker: FakeBlendMaker(), isFake: true, defaults: defaults)
        model.automix = mixer
        mixer.enabled = true
        await startSong()
        let lined = await wait(40) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        XCTAssertEqual(model.currentTrack?.key, tracks[0].key)
        model.testJumpHold = 0.5
        model.seek(to: 4)
        XCTAssertTrue(model.jumpIsWaiting)
        XCTAssertFalse(model.blendIsLinedUp)
        let done = await swapped()
        XCTAssertTrue(done)
        let moves = await movesOn(from: 4)
        XCTAssertTrue(moves)
        XCTAssertEqual(model.currentTrack?.key, tracks[0].key)
        let again = await wait(40) { self.model.blendIsLinedUp || self.model.currentTrack?.key != self.tracks[0].key }
        XCTAssertTrue(again && self.model.blendIsLinedUp, "the blend was not lined up again after the jump")
        let handed = await wait(60) { self.model.handoverReports.count == 1 }
        XCTAssertTrue(handed, "the song did not change with the blend")
        XCTAssertEqual(model.currentTrack?.key, tracks[1].key)
    }

    // Paused: nothing is heard, so the file is loaded at once, as before.
    func testAPausedSong() async throws {
        await startSong()
        model.pause(soft: false)
        model.seek(to: 15)
        XCTAssertFalse(model.jumpIsWaiting)
        XCTAssertTrue(model.jumpReports.isEmpty)
        XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, 1)
        let there = await wait(10) { abs(self.model.elapsed() - 15) < 0.05 }
        XCTAssertTrue(there)
        XCTAssertFalse(model.isPlaying)
    }

    // A new speed during the wait: the spare starts at it.
    func testANewSpeedDuringTheWait() async throws {
        let saved = UserDefaults.standard.object(forKey: PlaybackSpeed.key)
        defer { restore(saved, PlaybackSpeed.key) }
        model.testJumpHold = 0.5
        await startSong()
        model.seek(to: 10)
        UserDefaults.standard.set(1.25, forKey: PlaybackSpeed.key)
        model.speedChanged()
        let done = await swapped()
        XCTAssertTrue(done)
        let moving = await movesOn(from: 10)
        XCTAssertTrue(moving)
        let at = model.elapsed(), from = ProcessInfo.processInfo.systemUptime
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual((model.elapsed() - at) / (ProcessInfo.processInfo.systemUptime - from), 1.25, accuracy: 0.1)
    }

    // The swap is the same listen: the play is not counted again.
    func testTheHistoryCountsOnePlay() async throws {
        await startSong()
        let version = listening.historyVersion
        let plays = listening.playCount(tracks[0])
        model.seek(to: 15)
        let done = await swapped()
        XCTAssertTrue(done)
        let moves = await movesOn(from: 15)
        XCTAssertTrue(moves)
        XCTAssertEqual(listening.playCount(tracks[0]), plays)
        XCTAssertEqual(listening.historyVersion, version, "the jump closed the listen")
    }
}
