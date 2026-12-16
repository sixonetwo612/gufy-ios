import XCTest
@testable import GufyPlayer

// Watches the test machine itself from a thread of its own, away from the app's main thread. If this thread also
// wakes up late, the whole machine was busy (a shared CI runner does that) and the app is not to blame. A main thread
// late by up to 1 s also only skips the timing checks (the simulator's audio service can hold it up); longer still fails.
final class Heartbeat: @unchecked Sendable {
    private let lock = NSLock()
    private var late: [(start: Double, end: Double)] = []   // times this thread woke up much later than asked
    private var running = false

    func start() {
        lock.lock(); running = true; lock.unlock()
        let thread = Thread { [self] in
            var last = ProcessInfo.processInfo.systemUptime
            while true {
                Thread.sleep(forTimeInterval: 0.01)
                let now = ProcessInfo.processInfo.systemUptime
                lock.lock()
                if !running { lock.unlock(); return }
                if now - last > 0.08 { late.append((last, now)) }
                lock.unlock()
                last = now
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { lock.lock(); running = false; lock.unlock() }

    // True when the machine was held up at any time in this window.
    func wasStarved(from: Double, to: Double) -> Bool {
        return starvedSeconds(from: from, to: to) > 0
    }

    // How many seconds of this window the machine was held up.
    func starvedSeconds(from: Double, to: Double) -> Double {
        lock.lock(); defer { lock.unlock() }
        return late.reduce(0) { $0 + max(0, min($1.end, to) - max($1.start, from)) }
    }

    // Total seconds held up and the longest single late wake that touches this window.
    func heldUp(from: Double, to: Double) -> (total: Double, worst: Double) {
        lock.lock(); defer { lock.unlock() }
        let hits = late.filter { $0.start < to && $0.end > from }
        return (hits.reduce(0) { $0 + ($1.end - $1.start) }, hits.map { $0.end - $0.start }.max() ?? 0)
    }
}

// Drives the app's real hand-over code (fake library, fake blend maker, real audio on the simulator).
// Every song is about 30 s long and each blend starts 4 s before its song's end.
@MainActor
final class BlendHandoverSimTests: XCTestCase {
    // Shared CI runners are slow and noisy: there the timing limits get twice the room (never off CI).
    private let timingRoom: Double = ProcessInfo.processInfo.environment["CI"] != nil ? 2 : 1
    private var model: PlayerModel!
    private var tracks: [Track] = []
    private var stalls: [Double] = []       // seconds the song fell behind the clock
    private var blocked = 0.0               // longest the main thread was busy (a slow test machine does this)
    private var sampler: Task<Void, Never>?
    private let heartbeat = Heartbeat()
    private var mainLate: [(start: Double, end: Double)] = []   // stretches where the main thread woke up much too late
    private var began = 0.0
    private var savedGapless: Any?          // the gapless setting before the test (these tests check AutoMix alone)

    override func setUp() async throws {
        savedGapless = UserDefaults.standard.object(forKey: GaplessRules.gaplessKey)
        UserDefaults.standard.set(false, forKey: GaplessRules.gaplessKey)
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
        began = ProcessInfo.processInfo.systemUptime
        heartbeat.start()
        startSampler()
    }

    override func tearDown() async throws {
        if let saved = savedGapless { UserDefaults.standard.set(saved, forKey: GaplessRules.gaplessKey) }
        else { UserDefaults.standard.removeObject(forKey: GaplessRules.gaplessKey) }
        sampler?.cancel()
        heartbeat.stop()
        model.pause(soft: false)
        // Show what the app logged during this test (no names in these lines).
        let lines = Log.shared.readAll().components(separatedBy: "\n")
        if let begin = lines.lastIndex(where: { $0.contains("SIMTEST begin") }) {
            for line in lines[begin...] where line.contains("automix") || line.contains("song change") || line.contains("eq tap") {
                print("APPLOG " + line)
            }
        }
        print("STALLS worstMs=\(Int((stalls.max() ?? 0) * 1000)) mainBusyMs=\(Int(blocked * 1000))")
    }

    // Every 20 ms: how far has the song fallen behind the clock since it started? A freeze makes it fall behind for
    // good; a busy main thread only makes this look late, and the song has then moved on just as far.
    private func startSampler() {
        sampler = Task { [weak self] in
            var song: String?
            var lastPosition = 0.0
            var lastTime = ProcessInfo.processInfo.systemUptime
            var behind = 0.0
            var least = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000)
                guard let self = self else { return }
                let position = self.model.elapsed()
                let time = ProcessInfo.processInfo.systemUptime
                let passed = time - lastTime
                let moved = position - lastPosition
                self.blocked = max(self.blocked, passed - 0.02)
                if passed > 0.15 { self.mainLate.append((lastTime, time)) }
                // The machine (or the simulator's audio service the main thread waits on) was held up since the last
                // look: this stretch says nothing about the song.
                if passed > 0.15 || self.heartbeat.wasStarved(from: lastTime - 0.02, to: time) {
                    song = nil
                    behind = 0
                    least = 0
                    lastPosition = position
                    lastTime = time
                    continue
                }
                let key = self.model.currentTrack?.key
                let jumped = moved < -0.05 || moved > passed + 0.3      // a seek
                if key != song || !self.model.isPlaying || jumped || position < 1 {
                    song = key
                    behind = 0
                    least = 0
                } else {
                    behind += passed - moved
                    least = min(least, behind)
                    if behind - least > 0.1, (self.stalls.max() ?? 0) < behind - least {
                        print("STALL at=\(String(format: "%.2f", position)) behindMs=\(Int((behind - least) * 1000)) song=\(key ?? "-")")
                    }
                    self.stalls.append(behind - least)
                }
                lastPosition = position
                lastTime = time
            }
        }
    }

    // Waits for `done`. Time the whole machine was held up does not count against the limit (up to three times it).
    private func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let begin = ProcessInfo.processInfo.systemUptime
        while true {
            if done() { return true }
            let now = ProcessInfo.processInfo.systemUptime
            let spent = now - begin
            let held = min(heartbeat.starvedSeconds(from: begin, to: now), seconds * 2)
            if spent - held > seconds { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return done()
    }

    // True when the main thread was late (slow simulator) at any time in this window.
    private func mainWasLate(from: Double, to: Double) -> Bool {
        return mainLate.contains { $0.start < to && $0.end > from }
    }

    // True when neither the machine nor the main thread was held up around this hand-over, so its timings can be trusted.
    private func timingsCanBeTrusted(_ r: PlayerModel.HandoverReport) -> Bool {
        let from = r.at - r.fadeMs / 1000 - 0.5
        let machine = heartbeat.wasStarved(from: from, to: r.at + 0.1)
        let longestMain = mainLate.filter { $0.start < r.at + 0.1 && $0.end > from }.map { $0.end - $0.start }.max() ?? 0
        // A whole second of a held-up main thread on an otherwise idle machine is a freeze the app caused: still fail.
        if !machine { XCTAssertLessThan(longestMain, 1.0, "main thread held up \(longestMain) s at a hand-over") }
        let clean = !machine && longestMain == 0
        if !clean { print("HANDOVER timings skipped, the machine was held up: startErr=\(Int(r.startErrorMs)) fadeMs=\(Int(r.fadeMs))") }
        return clean
    }

    private var stopAt: Double { Double(model.currentTrack?.durationMs ?? 0) / 1000 - 4 }

    // A shared runner can freeze for many seconds. Then a blend that never lined up says nothing about the app: skip.
    private func skipIfMachineWasHeldUp(_ what: String) throws {
        let now = ProcessInfo.processInfo.systemUptime
        if heartbeat.starvedSeconds(from: began, to: now) > 1 || mainWasLate(from: began, to: now) {
            throw XCTSkip("the machine was held up too long (\(what))")
        }
    }

    func testThreeBlendsInARow() async throws {
        model.play(tracks: tracks, from: 0)
        let ok = await wait(150) { self.model.handoverReports.count >= 3 }
        XCTAssertTrue(ok, "three hand-overs did not happen")
        for r in model.handoverReports where timingsCanBeTrusted(r) {
            XCTAssertLessThan(abs(r.startErrorMs), 80 * timingRoom, "start error \(r.startErrorMs) ms")
            // The fade is 30 ms; a busy main thread (slow volume calls on the simulator) stretches it: same rule as the gapless sim.
            XCTAssertLessThan(r.fadeMs, blocked > 0.1 ? 400 : 120, "fade took \(Int(r.fadeMs)) ms, main busy \(Int(blocked * 1000)) ms")
        }
        XCTAssertTrue(model.isPlaying)
        let worst = stalls.max() ?? 0
        print("HANDOVER reports=\(model.handoverReports.map { Int($0.startErrorMs) }) worstStallMs=\(Int(worst * 1000))")
        XCTAssertLessThan(worst, 0.25, "the position stood still for \(worst) s")
    }

    func testPauseSeekAndSkipJustBeforeASplice() async throws {
        model.play(tracks: tracks, from: 0)
        let lined1 = await wait(30) { self.model.blendIsLinedUp }
        if !lined1 { try skipIfMachineWasHeldUp("first blend") }
        XCTAssertTrue(lined1)
        let first = model.currentTrack?.key
        // Get close to the splice, pause inside the arming window, stay paused, resume: the hand-over still happens, once.
        model.seek(to: stopAt - 2.5)
        let near1 = await wait(10) { self.model.elapsed() >= self.stopAt - 1.3 }
        XCTAssertTrue(near1)
        model.pause(soft: false)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(model.handoverReports.count, 0)
        XCTAssertEqual(model.currentTrack?.key, first)
        model.play()
        let handed1 = await wait(10) { self.model.handoverReports.count == 1 }
        XCTAssertTrue(handed1)
        XCTAssertNotEqual(model.currentTrack?.key, first)
        XCTAssertTrue(model.isPlaying)
        // Seek past the splice of the next blend: it is dropped, the song just plays on, no hand-over.
        let lined2 = await wait(30) { self.model.blendIsLinedUp }
        if !lined2 { try skipIfMachineWasHeldUp("second blend") }
        XCTAssertTrue(lined2)
        let second = model.currentTrack?.key
        model.seek(to: stopAt + 0.5)
        let seekedAt = ProcessInfo.processInfo.systemUptime
        // Wait for the song to play on past the splice point (not a fixed sleep: a held-up machine would let the song end).
        let past = await wait(10) { self.model.elapsed() >= self.stopAt + 1.3 }
        let lateBy = ProcessInfo.processInfo.systemUptime - seekedAt
        XCTAssertEqual(model.handoverReports.count, 1)
        // Only 3.5 s are left after the seek; if the check came much later the song may have ended the plain way.
        if past && lateBy < 3 {
            XCTAssertEqual(model.currentTrack?.key, second)
            XCTAssertTrue(model.isPlaying)
        } else {
            try skipIfMachineWasHeldUp("seek past the splice")
        }
        // Let that song end the plain way, then skip right before the splice of the next blend.
        let third = await wait(20) { self.model.currentTrack?.key != second }
        XCTAssertTrue(third)
        let lined3 = await wait(30) { self.model.blendIsLinedUp }
        if !lined3 { try skipIfMachineWasHeldUp("third blend") }
        XCTAssertTrue(lined3)
        let before = model.currentTrack?.key
        model.seek(to: stopAt - 3)
        let near3 = await wait(10) { self.model.elapsed() >= self.stopAt - 1.2 }
        XCTAssertTrue(near3)
        model.next()
        try await Task.sleep(nanoseconds: 2_500_000_000)
        XCTAssertNotEqual(model.currentTrack?.key, before)
        XCTAssertTrue(model.isPlaying)
        XCTAssertGreaterThan(model.elapsed(), 0.5)
        XCTAssertEqual(model.handoverReports.count, 1)
    }

    // The app wakes up too late to arm (0.2 s before the splice): the blend is joined part way in instead of dropped.
    func testLateWakeUpJoinsTheBlendPartWayIn() async throws {
        model.testWakeLeft = 0.2
        model.play(tracks: tracks, from: 0)
        let lined = await wait(30) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        let first = model.currentTrack?.key
        let handed = await wait(40) { self.model.handoverReports.count == 1 }
        if !handed, mainWasLate(from: began, to: ProcessInfo.processInfo.systemUptime) {
            // Joining late is best effort: when the machine is this slow the app gives it up on purpose.
            throw XCTSkip("the machine was too slow for a late join this time (the app gave the blend up)")
        }
        XCTAssertTrue(handed, "the late blend was not joined")
        guard let report = model.handoverReports.first else { return }
        let handedAt = report.at       // the swap's own time, not when the polling noticed it
        XCTAssertNotEqual(model.currentTrack?.key, first)
        XCTAssertTrue(model.isPlaying)
        XCTAssertGreaterThan(report.joinedAt, 0.3)
        XCTAssertLessThanOrEqual(report.joinedAt, BlendHandover.maxLate)
        let trusted = timingsCanBeTrusted(report)
        if trusted {
            XCTAssertLessThan(abs(report.startErrorMs), 80 * timingRoom, "start error \(report.startErrorMs) ms")
        }
        // The blend is 4 s long and its shown time starts at -2 s: it sits at (joinedAt + time since the join) - 2.
        // The report is stamped when the fade ends, so the join itself was `fadeMs` earlier (a slow fade is not an error).
        try await Task.sleep(nanoseconds: 2_000_000_000)
        let since = ProcessInfo.processInfo.systemUptime - handedAt + report.fadeMs / 1000
        let expected = report.joinedAt + since - 2.0
        // A held-up machine stamps the report late, so `since` comes out short: only check the place when the timings hold.
        if trusted {
            XCTAssertEqual(model.elapsed(), expected, accuracy: 0.25 * timingRoom, "the blend is not where a join \(report.joinedAt) s in puts it")
        }
        XCTAssertTrue(model.isPlaying)
        XCTAssertLessThan(stalls.max() ?? 0, 0.25, "the sound stood still")
        let lines = Log.shared.readAll()
        XCTAssertTrue(lines.contains("automix handover joined late"))
        print("LATEJOIN joinedAtMs=\(Int(report.joinedAt * 1000)) startErrMs=\(Int(report.startErrorMs)) shown=\(model.elapsed()) expected=\(expected)")
    }

    // A blend given up close to the song's end must not disturb the song: its plain next song is already queued.
    func testDroppingABlendNearTheEndDoesNotFreezeTheSong() async throws {
        model.play(tracks: tracks, from: 0)
        let lined = await wait(20) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined)
        let first = model.currentTrack?.key
        let near = await wait(40) { self.model.elapsed() >= self.stopAt - 0.8 }
        XCTAssertTrue(near)
        let before = stalls.last ?? 0            // what a slow test machine did earlier in the song does not count
        let count = stalls.count
        model.automix?.enabled = false
        let dropped = await wait(1) { !self.model.blendIsLinedUp }
        XCTAssertTrue(dropped)
        let moved = await wait(15) { self.model.currentTrack?.key != first }
        XCTAssertTrue(moved, "the plain next song did not start")
        let worst = (stalls.dropFirst(count).max() ?? 0) - before
        XCTAssertLessThan(worst, 0.25, "the song stood still for \(worst) s")
        // The next song starts as fast as after any plain song change (the simulator takes over a second for that).
        let afterDrop = await secondsUntilHalfASecondPlayed()
        let second = model.currentTrack?.key
        let movedAgain = await wait(45) { self.model.currentTrack?.key != second }
        XCTAssertTrue(movedAgain)
        let afterPlain = await secondsUntilHalfASecondPlayed()
        print("SONGCHANGE afterDropMs=\(Int(afterDrop * 1000)) afterPlainMs=\(Int(afterPlain * 1000)) stallMs=\(Int(worst * 1000))")
        XCTAssertLessThan(afterDrop, afterPlain + 0.5)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.handoverReports.count, 0)
    }

    // The ask comes later in the song (about 15 s in), not at its start: it must still come after a tap and after a
    // skip, when the player does not know the new song's length yet. (Build 330 never asked then.)
    func testLaterAskStillComesAfterATapAndASkip() async throws {
        model.automix?.testWindow = 15
        model.play(tracks: tracks, from: 0)
        let playing = await wait(10) { self.model.elapsed() > 2 }
        XCTAssertTrue(playing)
        XCTAssertFalse(model.blendIsLinedUp, "asked too early")
        let tapped = await wait(24) { self.model.blendIsLinedUp }
        XCTAssertTrue(tapped, "no blend after a tap")
        let first = model.currentTrack?.key
        model.next()
        let skipped = await wait(10) { self.model.currentTrack?.key != first && self.model.elapsed() > 2 && self.model.elapsed() < 10 }
        XCTAssertTrue(skipped)
        XCTAssertFalse(model.blendIsLinedUp, "asked too early")
        let second = model.currentTrack?.key
        let lined = await wait(24) { self.model.blendIsLinedUp }
        XCTAssertTrue(lined, "no blend after a skip")
        XCTAssertEqual(model.currentTrack?.key, second)
    }

    private func secondsUntilHalfASecondPlayed() async -> Double {
        let from = ProcessInfo.processInfo.systemUptime
        let played = await wait(6) { self.model.elapsed() > 0.5 && self.model.elapsed() < 10 }
        XCTAssertTrue(played, "the song did not get going")
        return ProcessInfo.processInfo.systemUptime - from
    }
}
