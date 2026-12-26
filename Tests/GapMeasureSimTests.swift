import XCTest
@testable import GufyPlayer

// Measures the pauses listeners hear as "gaps" (PLAN-gaps.md, suspects b and c). The simulator is slow, so only the
// difference between two ways of doing the same thing counts. The numbers are printed as GAPMEASURE lines.
@MainActor
final class GapMeasureSimTests: XCTestCase {
    private var model: PlayerModel!
    private var app: AppModel!
    private var folder: URL!

    private func clearSettings() {
        for key in [GaplessRules.gaplessKey, GaplessRules.skipSilenceKey, SongsAhead.key] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func makeModel(_ extra: [String]) {
        app = AppModel(arguments: ["-FakePlex", "-FakeShortSongs"] + extra)
        model = PlayerModel(app: app, listening: ListeningModel(app: app))
        Log.shared.write("SIMTEST begin")
    }

    override func setUp() async throws {
        clearSettings()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gapmeasure-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        model?.pause(soft: false)
        FakeTone.fullQuality = false
        FakeTone.quietEdges = false
        clearSettings()
        try? FileManager.default.removeItem(at: folder)
        for line in logLines() where line.contains("song change") || line.contains("gapless") { print("APPLOG " + line) }
    }

    private func logLines() -> [String] {
        let lines = Log.shared.readAll().components(separatedBy: "\n")
        guard let begin = lines.lastIndex(where: { $0.contains("SIMTEST begin") }) else { return [] }
        return Array(lines[begin...])
    }

    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let begin = now()
        while now() - begin < seconds {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return done()
    }

    private func median(_ values: [Double]) -> Double { values.isEmpty ? .nan : values.sorted()[values.count / 2] }

    // One jump. `spot`: seconds from the tap on the bar until the song moves on from the new spot. `silence`: how much of
    // that nothing moved at all, from the players' own clocks (the old spot may play on until the new one is there).
    // `way` makes the jump; by default it is a tap on the bar.
    private func jump(to target: Double, way: (() -> Void)? = nil) async -> (spot: Double, silence: Double) {
        let old = model.testSound
        var oldAt = old?.seconds ?? 0
        let from = now()
        if let way { way() } else { model.seek(to: target) }
        let ok = await wait(15) {
            // The old spot: the same item, not yet at the new one.
            if let sound = self.model.testSound, sound.item == old?.item, abs(sound.seconds - target) > 2 { oldAt = max(oldAt, sound.seconds) }
            return self.model.elapsed() > target + 0.2 && self.model.elapsed() < target + 5
        }
        XCTAssertTrue(ok, "the jump did not land")
        let spot = now() - from - (model.elapsed() - target)
        return (spot, max(0, spot - (oldAt - (old?.seconds ?? 0))))
    }

    // Suspect (b): a jump in a song that began while it was downloading carries on from the finished file; a plain jump
    // does not. `before` is the old way (empty the player, load the file), `after` the spare player.
    func testJumpInASongThatBeganWhileDownloading() async throws {
        FakeTone.fullQuality = true
        makeModel([])
        UserDefaults.standard.set(false, forKey: GaplessRules.gaplessKey)
        var streamed: Set<String> = []        // emptied before each song: it "downloads" again
        let folder = self.folder!
        model.testDownload = { track in
            // Only the first time a song is loaded: after that its file is here.
            guard streamed.insert(track.key).inserted, let file = FakeTone.file(for: track, in: folder) else { return nil }
            let source = PlaybackSource(cacheKey: track.key, fileExtension: "wav", request: URLRequest(url: file), streamURL: file)
            let download = SongDownload(source: source, finalFile: folder.appendingPathComponent("landed-\(UUID().uuidString).wav"))
            download.start(session: .shared)
            return download
        }
        var spots: [String: [Double]] = [:]
        var silences: [String: [Double]] = [:]
        func note(_ way: String, _ result: (spot: Double, silence: Double)) {
            spots[way, default: []].append(result.spot)
            silences[way, default: []].append(result.silence)
        }
        for (n, track) in (app.index.tracks.prefix(4) + app.index.tracks.prefix(4)).enumerated() {
            let old = n % 2 == 0
            streamed.removeAll()
            model.play(tracks: [track], from: 0)
            let playing = await wait(20) { self.model.elapsed() > 1 && self.model.elapsed() < 10 }
            XCTAssertTrue(playing)
            let before = logLines().filter { $0.contains("reason=exact") }.count
            let swaps = model.jumpReports.count
            if old {
                note("before", await jump(to: 15) { self.model.loadCurrent(play: true, reason: "exact", startAt: 15) })
            } else {
                note("after", await jump(to: 15))
                XCTAssertEqual(model.jumpReports.count, swaps + 1, "the spare player was not used")
            }
            XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, before + 1, "the finished file was not loaded")
            try await Task.sleep(for: .milliseconds(500))
            note("plain", await jump(to: 10))          // the same song, now from its file
            XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, before + 1)
        }
        for way in ["before", "after", "plain"] {
            let spot = spots[way] ?? [], silence = silences[way] ?? []
            print("GAPMEASURE jump \(way): tapToSpotMs=\(spot.map { Int($0 * 1000) }) median=\(Int(median(spot) * 1000)) silenceMs=\(silence.map { Int($0 * 1000) }) median=\(Int(median(silence) * 1000))")
        }
        for r in model.jumpReports { print("GAPMEASURE swap waitMs=\(Int(r.waitMs)) silenceMs=\(Int(r.silenceMs ?? -1)) startErrMs=\(Int(r.startErrorMs))") }
        XCTAssertLessThan(median(silences["after"] ?? []), median(silences["before"] ?? []) / 2, "the silence is not shorter")
    }

    // Suspect (c): the silence between two songs (1.5 s quiet end, 1.0 s quiet start) with a join, with a join that is
    // given up at the last moment, and without joins at all.
    func testSilenceAfterADroppedJoin() async throws {
        makeModel(["-FakeQuietEdges"])
        var seen = Set<String>()
        let songs = app.index.tracks.filter { seen.insert($0.albumKey).inserted }.prefix(3)
        XCTAssertEqual(songs.count, 3)
        var results: [String: [Double]] = [:]
        for way in ["join", "dropped", "plain", "join", "dropped", "plain"] {
            UserDefaults.standard.set(way != "plain", forKey: GaplessRules.gaplessKey)
            model.testWakeLeft = way == "dropped" ? -0.8 : nil      // wakes up too late even for a late join
            model.play(tracks: Array(songs), from: 0)
            let started = await wait(20) { self.model.elapsed() > 0.3 && self.model.elapsed() < 10 }
            XCTAssertTrue(started)
            let first = model.currentTrack?.key
            let length = Double(model.currentTrack?.durationMs ?? 0) / 1000
            model.seek(to: length - 12)
            let reports = model.handoverReports.count
            // The old song's last sound...
            let over = await wait(40) { self.model.currentTrack?.key != first || self.model.elapsed() >= length - 1.5 }
            XCTAssertTrue(over)
            let ended = model.currentTrack?.key == first ? now() - (model.elapsed() - (length - 1.5)) : now()
            // ...and the next one's first.
            let heard = await wait(15) { self.model.currentTrack?.key != first && self.model.elapsed() >= 1.05 && self.model.elapsed() < 6 }
            XCTAssertTrue(heard, "\(way): the next song did not start")
            let silence = now() - (model.elapsed() - 1.0) - ended
            let joined = model.handoverReports.count > reports
            print("GAPMEASURE change way=\(way) joined=\(joined) silenceMs=\(Int(silence * 1000))")
            if way != "join" { XCTAssertFalse(joined) }
            if way != "join" || joined { results[way, default: []].append(silence) }
        }
        print("GAPMEASURE change summary ms: \(results.mapValues { $0.map { Int($0 * 1000) } })")
    }
}
