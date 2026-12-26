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

    // Seconds without sound after a jump: from the tap on the bar until the song moves on from the new spot.
    private func jump(to target: Double) async -> Double {
        let from = now()
        model.seek(to: target)
        let ok = await wait(15) { self.model.elapsed() > target + 0.2 && self.model.elapsed() < target + 5 }
        XCTAssertTrue(ok, "the jump did not land")
        return now() - from - (model.elapsed() - target)
    }

    // Suspect (b): a jump in a song that began while it was downloading loads the finished file; a plain jump does not.
    func testJumpInASongThatBeganWhileDownloading() async throws {
        FakeTone.fullQuality = true
        makeModel([])
        UserDefaults.standard.set(false, forKey: GaplessRules.gaplessKey)
        var streamed: Set<String> = []
        let folder = self.folder!
        model.testDownload = { track in
            // Only the first time a song is loaded: after that its file is here.
            guard streamed.insert(track.key).inserted, let file = FakeTone.file(for: track, in: folder) else { return nil }
            let source = PlaybackSource(cacheKey: track.key, fileExtension: "wav", request: URLRequest(url: file), streamURL: file)
            let download = SongDownload(source: source, finalFile: folder.appendingPathComponent("landed-\(track.key).wav"))
            download.start(session: .shared)
            return download
        }
        var reloads: [Double] = []
        var plains: [Double] = []
        for track in app.index.tracks.prefix(4) {
            model.play(tracks: [track], from: 0)
            let playing = await wait(20) { self.model.elapsed() > 1 && self.model.elapsed() < 10 }
            XCTAssertTrue(playing)
            let before = logLines().filter { $0.contains("reason=exact") }.count
            reloads.append(await jump(to: 15))
            XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, before + 1, "the finished file was not loaded")
            try await Task.sleep(for: .milliseconds(500))
            plains.append(await jump(to: 10))          // the same song, now from its file
            XCTAssertEqual(logLines().filter { $0.contains("reason=exact") }.count, before + 1)
        }
        print("GAPMEASURE jump: afterDownloadMs=\(reloads.map { Int($0 * 1000) }) plainMs=\(plains.map { Int($0 * 1000) }) medians=\(Int(median(reloads) * 1000))/\(Int(median(plains) * 1000))")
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
