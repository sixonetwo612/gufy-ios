import XCTest
import AVFoundation
@testable import GufyPlayer

// Measures how long a song takes to start when it is opened the way PlayerModel.localItem opens a file
// (with AVURLAssetPreferPreciseDurationAndTimingKey on) compared with the key off. Measurement only:
// it prints one STARTTIME line per case and only asserts that each file becomes ready.
// The long headerless MP3 is made by repeating the bytes of a 10 s constant-bitrate MP3 that has no
// Xing/LAME header, so AVFoundation has no table to read the length from.
final class SongStartTimingTests: XCTestCase {
    private func resource(_ name: String, _ ext: String) throws -> URL {
        let bundle = Bundle(for: SongStartTimingTests.self)
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        if let all = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
           let url = all.first(where: { $0.deletingPathExtension().lastPathComponent == name }) { return url }
        throw XCTSkip("missing resource \(name).\(ext)")
    }

    // Runs the main run loop until the condition is true or the time is up.
    private func spin(until timeout: TimeInterval, _ done: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    }

    // One run: returns (ms to readyToPlay, ms to playing; -1 when it never played within 15 s).
    private func startOnce(_ url: URL, precise: Bool) -> (ready: Double, playing: Double) {
        let begin = CACurrentMediaTime()
        // Same call as PlayerModel.localItem, with the key switched by the test.
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: precise]))
        let player = AVPlayer(playerItem: item)
        var readyAt = -1.0
        var playingAt = -1.0
        player.play()
        spin(until: 30) {
            let now = (CACurrentMediaTime() - begin) * 1000
            if readyAt < 0 && item.status == .readyToPlay { readyAt = now }
            if readyAt >= 0 && playingAt < 0 && player.timeControlStatus == .playing { playingAt = now }
            if item.status == .failed { return true }
            return readyAt >= 0 && (playingAt >= 0 || now - readyAt > 15_000)
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        return (readyAt, playingAt)
    }

    private func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.isEmpty ? -1 : s[s.count / 2]
    }

    private func measure(kind: String, url: URL) {
        for precise in [true, false] {
            var ready: [Double] = []
            var playing: [Double] = []
            for _ in 0..<5 {
                let r = startOnce(url, precise: precise)
                ready.append(r.ready)
                playing.append(r.playing)
            }
            let worst = max(ready.max() ?? -1, playing.max() ?? -1)
            print(String(format: "STARTTIME kind=%@ precise=%@ readyMs=%.1f playingMs=%.1f worstMs=%.1f",
                         kind, precise ? "true" : "false", median(ready), median(playing), worst))
            // The app always opens files with the key on, so only that case must play. With the key off the simulator
            // refuses the WAV (FigFilePlayer err -12864); that case is printed as -1 and is a comparison only.
            if precise { XCTAssertFalse(ready.contains(where: { $0 < 0 }), "\(kind) precise=\(precise) never became ready") }
        }
    }

    // A temp file of `copies` repeats of `source`.
    private func repeated(_ source: URL, copies: Int, name: String) throws -> URL {
        let data = try Data(contentsOf: source)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: out)
        FileManager.default.createFile(atPath: out.path, contents: nil)
        let handle = try FileHandle(forWritingTo: out)
        for _ in 0..<copies { handle.write(data) }
        try handle.close()
        return out
    }

    func testSongStartTimes() throws {
        // 24 x 10 s = 4 minutes, no Xing header.
        let long = try repeated(try resource("decodetiming_mp3_cbr", "mp3"), copies: 24, name: "starttime_long_noxing.mp3")
        defer { try? FileManager.default.removeItem(at: long) }
        measure(kind: "mp3_noxing_4min", url: long)
        measure(kind: "mp3_noxing_10s", url: try resource("decodetiming_mp3_cbr", "mp3"))
        measure(kind: "mp3_xing_10s", url: try resource("decodetiming_mp3_xing", "mp3"))
        measure(kind: "m4a_10s", url: try resource("decodetiming_m4a", "m4a"))
        measure(kind: "flac_10s", url: try resource("decodetiming_flac", "flac"))
        measure(kind: "wav_10s", url: try resource("decodetiming_orig", "wav"))
    }
}
