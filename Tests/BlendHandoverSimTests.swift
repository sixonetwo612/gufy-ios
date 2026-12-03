import XCTest
@testable import GufyPlayer

// Drives the app's real hand-over code (fake library, fake blend maker, real audio on the simulator).
// Every song is about 30 s long and each blend starts 4 s before its song's end.
@MainActor
final class BlendHandoverSimTests: XCTestCase {
    private var model: PlayerModel!
    private var tracks: [Track] = []
    private var stalls: [Double] = []
    private var sampler: Task<Void, Never>?

    override func setUp() async throws {
        let app = AppModel(arguments: ["-FakePlex", "-FakeShortSongs"])
        let listening = ListeningModel(app: app)
        model = PlayerModel(app: app, listening: listening)
        let defaults = UserDefaults(suiteName: "handover.sim.tests")!
        defaults.removePersistentDomain(forName: "handover.sim.tests")
        let mixer = AutoMixModel(maker: FakeBlendMaker(), isFake: true, defaults: defaults)
        mixer.enabled = true
        model.automix = mixer
        tracks = Array(app.index.tracks.prefix(8))
        Log.shared.write("SIMTEST begin")
        startSampler()
    }

    override func tearDown() async throws {
        sampler?.cancel()
        model.pause(soft: false)
        // Show what the app logged during this test (no names in these lines).
        let lines = Log.shared.readAll().components(separatedBy: "\n")
        if let begin = lines.lastIndex(where: { $0.contains("SIMTEST begin") }) {
            for line in lines[begin...] where line.contains("automix") || line.contains("song change") || line.contains("eq tap") {
                print("APPLOG " + line)
            }
        }
        print("STALLS worstMs=\(Int((stalls.max() ?? 0) * 1000))")
    }

    // Every 20 ms: how long has the song position not moved while "playing"? (a freeze shows up here)
    private func startSampler() {
        sampler = Task { [weak self] in
            var last = -1.0
            var since = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000)
                guard let self = self else { return }
                let now = self.model.elapsed()
                if !self.model.isPlaying || abs(now - last) > 0.0005 {
                    if self.model.isPlaying, last >= 0, now >= last { self.stalls.append(Date().timeIntervalSince(since)) }
                    last = now
                    since = Date()
                }
            }
        }
    }

    private func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return done()
    }

    private var stopAt: Double { Double(model.currentTrack?.durationMs ?? 0) / 1000 - 4 }

    func testThreeBlendsInARow() async throws {
        model.play(tracks: tracks, from: 0)
        let ok = await wait(150) { self.model.handoverReports.count >= 3 }
        XCTAssertTrue(ok, "three hand-overs did not happen")
        for r in model.handoverReports {
            XCTAssertLessThan(abs(r.startErrorMs), 80, "start error \(r.startErrorMs) ms")
            XCTAssertLessThan(r.fadeMs, 100)
        }
        XCTAssertTrue(model.isPlaying)
        let worst = stalls.max() ?? 0
        print("HANDOVER reports=\(model.handoverReports.map { Int($0.startErrorMs) }) worstStallMs=\(Int(worst * 1000))")
        XCTAssertLessThan(worst, 0.25, "the position stood still for \(worst) s")
    }

    func testPauseSeekAndSkipJustBeforeASplice() async throws {
        model.play(tracks: tracks, from: 0)
        let ok1 = await wait(30) { self.model.blendIsLinedUp }
        XCTAssertTrue(ok1)
        let first = model.currentTrack?.key
        // Pause inside the arming window, stay paused, resume: the hand-over still happens, once.
        model.seek(to: stopAt - 1.2)
        try await Task.sleep(nanoseconds: 400_000_000)
        model.pause()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(model.handoverReports.count, 0)
        model.play()
        let ok2 = await wait(10) { self.model.handoverReports.count == 1 }
        XCTAssertTrue(ok2)
        XCTAssertNotEqual(model.currentTrack?.key, first)
        XCTAssertTrue(model.isPlaying)
        // Seek past the splice of the next blend: it is dropped, the song just plays on, no hand-over.
        let ok3 = await wait(30) { self.model.blendIsLinedUp }
        XCTAssertTrue(ok3)
        let second = model.currentTrack?.key
        model.seek(to: stopAt + 1)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(model.handoverReports.count, 1)
        XCTAssertEqual(model.currentTrack?.key, second)
        XCTAssertTrue(model.isPlaying)
        // Skip right before a splice (if another blend is lined up): the next song plays, nothing doubles.
        model.seek(to: 1)
        let ok4 = await wait(30) { self.model.blendIsLinedUp }
        XCTAssertTrue(ok4)
        model.seek(to: stopAt - 0.6)
        model.next()
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertNotEqual(model.currentTrack?.key, second)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.handoverReports.count, 1)
    }
}
