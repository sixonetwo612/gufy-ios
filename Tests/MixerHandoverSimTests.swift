import XCTest
@testable import GufyPlayer

// The app's real hand-over with the stem mixer in use, on songs the mixer runs on (44.1 kHz stereo). The levels go
// straight to the taps: the demo's own mixer model never touches them. Each blend starts 4 s before its song's end.
@MainActor
final class MixerHandoverSimTests: XCTestCase {
    private var model: PlayerModel!
    private var mixer: AutoMixModel!
    private var tracks: [Track] = []
    private var savedGapless: Any?
    private let heartbeat = Heartbeat()
    private let window = 2048.0 / 44100

    override func setUp() async throws {
        savedGapless = UserDefaults.standard.object(forKey: GaplessRules.gaplessKey)
        UserDefaults.standard.set(false, forKey: GaplessRules.gaplessKey)
        FakeTone.fullQuality = true
        StemShared.shared.setLevels(.flat)
        let app = AppModel(arguments: ["-FakePlex", "-FakeShortSongs"])
        model = PlayerModel(app: app, listening: ListeningModel(app: app))
        let defaults = UserDefaults(suiteName: "mixerhandover.sim.tests")!
        defaults.removePersistentDomain(forName: "mixerhandover.sim.tests")
        mixer = AutoMixModel(maker: FakeBlendMaker(), isFake: true, defaults: defaults)
        model.automix = mixer
        tracks = Array(app.index.tracks.prefix(4))
        Log.shared.write("SIMTEST begin")
        heartbeat.start()
    }

    override func tearDown() async throws {
        if let saved = savedGapless { UserDefaults.standard.set(saved, forKey: GaplessRules.gaplessKey) }
        else { UserDefaults.standard.removeObject(forKey: GaplessRules.gaplessKey) }
        FakeTone.fullQuality = false
        heartbeat.stop()
        model.pause(soft: false)
        StemShared.shared.setLevels(.flat)
        for line in logLines() where line.contains("automix") || line.contains("handover") || line.contains("eq ") { print("APPLOG " + line) }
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
            try? await Task.sleep(for: .milliseconds(30))
        }
        return done()
    }

    private var stopAt: Double { Double(model.currentTrack?.durationMs ?? 0) / 1000 - 4 }

    // What StemMixerModel does when a slider moves.
    private func setMixer(_ on: Bool) {
        StemShared.shared.setLevels(on ? .noVoice : .flat)
        model.mixerSwitched()
    }

    private func checkHandover(outLate: Double, inLate: Double? = nil, _ name: String) async throws {
        let began = ProcessInfo.processInfo.systemUptime
        let handed = await wait(45) { self.model.handoverReports.count == 1 }
        if !handed, heartbeat.heldUp(from: began, to: ProcessInfo.processInfo.systemUptime).worst > 0.5 {
            throw XCTSkip("the machine was held up, the blend was given up")
        }
        XCTAssertTrue(handed, "no hand-over")
        guard let r = model.handoverReports.first else { return }
        print("MIXERHANDOVER \(name): outLateMs=\(Int(r.outLate * 1000)) inLateMs=\(Int(r.inLate * 1000)) heardMs=\(Int(r.outLateHeard * 1000))/\(Int(r.inLateHeard * 1000)) startErrMs=\(Int(r.startErrorMs)) fadeMs=\(Int(r.fadeMs)) joinedAt=\(r.joinedAt)")
        XCTAssertEqual(r.outLate, outLate, accuracy: 0.0001, "old song")
        if let inLate { XCTAssertEqual(r.inLate, inLate, accuracy: 0.0001, "new song") }
        // The plan must be what the taps really did.
        XCTAssertEqual(r.outLate, r.outLateHeard, accuracy: 0.0001, "old song: planned against real")
        XCTAssertEqual(r.inLate, r.inLateHeard, accuracy: 0.0001, "new song: planned against real")
        if !heartbeat.wasStarved(from: r.at - 1, to: r.at + 0.1) { XCTAssertLessThan(abs(r.startErrorMs), 80) }
        XCTAssertTrue(model.isPlaying)
    }

    // The case that was cut 46 ms short: the old song is still late, the new one is not.
    func testMixerSwitchedOffBeforeTheBlendIsMade() async throws {
        mixer.enabled = false
        setMixer(true)
        model.play(tracks: tracks, from: 0)
        let playing = await wait(20) { self.model.elapsed() > 3 }
        XCTAssertTrue(playing)
        setMixer(false)
        mixer.enabled = true
        let lined = await wait(20) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        try await checkHandover(outLate: window, inLate: 0, "off before the blend")
    }

    // The same on a phone that is busy: the main thread is held up just as the songs change.
    func testMixerSwitchedOffAndTheMainThreadHeldUpAtTheSplice() async throws {
        mixer.enabled = false
        setMixer(true)
        model.play(tracks: tracks, from: 0)
        let playing = await wait(20) { self.model.elapsed() > 3 }
        XCTAssertTrue(playing)
        setMixer(false)
        mixer.enabled = true
        let lined = await wait(20) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        let near = await wait(45) { self.model.elapsed() > self.stopAt - 0.1 }
        XCTAssertTrue(near)
        Thread.sleep(forTimeInterval: 0.35)
        try await checkHandover(outLate: window, inLate: 0, "off, held up at the splice")
    }

    func testMixerSwitchedOffAfterTheBlendIsLinedUp() async throws {
        mixer.enabled = true
        setMixer(true)
        model.play(tracks: tracks, from: 0)
        let lined = await wait(60) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        try await Task.sleep(for: .seconds(1))
        setMixer(false)
        // The new song is late only if its first sound was made before the switch: that is up to the system.
        try await checkHandover(outLate: window, "off after lined up")
    }

    func testMixerSwitchedOnAfterTheBlendIsLinedUp() async throws {
        mixer.enabled = true
        model.play(tracks: tracks, from: 0)
        let lined = await wait(60) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        try await Task.sleep(for: .seconds(1))
        setMixer(true)
        try await checkHandover(outLate: window, inLate: window, "on after lined up")
    }

    // The new player has already been told when to start: it is called off and planned again.
    func testMixerSwitchedOnWithTheStartPlanned() async throws {
        mixer.enabled = true
        model.play(tracks: tracks, from: 0)
        let lined = await wait(60) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        let planned = await wait(40) { self.logLines().contains { $0.contains("handover planned inMs") } }
        XCTAssertTrue(planned)
        setMixer(true)
        try await checkHandover(outLate: window, inLate: window, "on with the start planned")
        XCTAssertTrue(logLines().contains { $0.contains("planned again: mixer switched") })
    }
}
