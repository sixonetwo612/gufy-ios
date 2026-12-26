import XCTest
import AVFoundation
import Synchronization
@testable import GufyPlayer

// The stem mixer makes a song come out one window late (2048 frames, 46 ms at 44.1 kHz), and a song it ran on stays
// late after the mixer is switched off. The hand-over to the next song has to know how late each of the two songs
// REALLY is. These tests listen to what comes out of the app's own tap and compare that with what the hand-over
// is told (`StemShared.delay(ofItem:at:)`, from the note the tap writes).
@MainActor
final class MixerDelayTests: XCTestCase {
    private let rate = 44100
    private let window = 2048
    private let token = 987_701
    private var folder: URL!
    private var song: [Float] = []       // noise: only one delay fits
    private var url: URL!
    private var model: StemMixerModel!

    override func setUp() async throws {
        EQShared.shared.publish(filters: [], preampDB: 0)
        crossfeedAmountBits.store(Float(0).bitPattern, ordering: .relaxed)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mixerdelay-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var x: UInt32 = 11
        song = (0..<(12 * rate)).map { _ in
            x = x &* 1_664_525 &+ 1_013_904_223
            return Float(Int(x >> 16) % 16000 - 8000) / 32768
        }
        url = folder.appendingPathComponent("song.wav")
        try write(song, to: url)
        // The real model with its own settings, no song and no server: only its levels and its answer are used.
        let defaults = UserDefaults(suiteName: "mixerdelay-\(UUID().uuidString)")!
        model = StemMixerModel(client: ServerLyricsClientTests.makeClient(),
                               hashes: HashBook(file: folder.appendingPathComponent("hashes.json")),
                               app: AppModel(arguments: ["-FakePlex"], cacheFolder: folder),
                               isFake: false, defaults: defaults)
    }

    override func tearDown() async throws {
        model.levels = .flat
        model = nil
        VoiceShared.shared.setVoice(nil, frames: 0, channels: 0, rate: 0, lag: 0)?.deallocate()
        VoiceShared.shared.setItem(token: 0, offsetSeconds: 0, notBeforeSeconds: 0)
        VoiceShared.shared.setGains(a: 1, b: 0)
        StemShared.shared.setItem(token: 0)
        StemShared.shared.setLevels(.flat)
        StemShared.shared.setStage(on: false, layout: .around, lean: false)
        try? FileManager.default.removeItem(at: folder)
    }

    private func write(_ samples: [Float], to url: URL) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(rate), AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for c in 0..<2 { for n in 0..<samples.count { buffer.floatChannelData![c][n] = samples[n] } }
        try file.write(from: buffer)
    }

    // The song through the app's tap (left side). `flip` runs once, when `flipAt` seconds have come out.
    private func render(flipAt: Double? = nil, _ flip: () -> Void = {}) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .audio)[0]
        let mix = try XCTUnwrap(EQTap.makeMix(for: track, token: token, continuesPreviousAudio: true))
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false])
        output.audioMix = mix
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var all: [Float] = []
        var flipped = false
        while let piece = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(piece) else { continue }
            var bytes = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count * 4, destination: &bytes)
            for n in stride(from: 0, to: bytes.count, by: 2) { all.append(bytes[n]) }
            if let at = flipAt, !flipped, Double(all.count) >= at * Double(rate) { flipped = true; flip() }
        }
        XCTAssertEqual(reader.status, .completed, "\(String(describing: reader.error))")
        return all
    }

    // How many frames late the sound is at `seconds`, or nil when no delay up to 6000 frames fits.
    private func heardDelay(_ out: [Float], at seconds: Double) -> Int? {
        let from = Int(seconds * Double(rate))
        guard from >= 6000, from + 300 <= out.count else { return nil }
        for delay in 0..<6000 {
            var fits = true
            for n in stride(from: from, to: from + 300, by: 3) where abs(out[n] - song[n - delay]) > 0.002 { fits = false; break }
            if fits { return delay }
        }
        return nil
    }

    // What the hand-over is told, in frames, for the sound at `seconds`.
    private func told(at seconds: Double) -> Int {
        Int((StemShared.shared.delay(ofItem: token, at: seconds) * Double(rate)).rounded())
    }
    private var toldDelay: Int { told(at: 11) }

    func testMixerNeverUsed() async throws {
        let out = try await render()
        XCTAssertEqual(heardDelay(out, at: 11), 0)
        XCTAssertEqual(toldDelay, 0)
    }

    func testMixerOnForTheWholeSong() async throws {
        model.levels = .noVoice          // no masks here, so the plain sound comes out, one window late
        let out = try await render()
        XCTAssertEqual(heardDelay(out, at: 11), window)
        XCTAssertEqual(toldDelay, window)
    }

    func testMixerSwitchedOnMidSong() async throws {
        let out = try await render(flipAt: 3) { self.model.levels = .noVoice }
        XCTAssertEqual(heardDelay(out, at: 2), 0, "the switch must land in the middle of the song")
        XCTAssertEqual(heardDelay(out, at: 11), window)
        XCTAssertEqual(toldDelay, window)
        XCTAssertEqual(told(at: 2), 0)
    }

    // A next song that was made ready while the mixer was off, and then the mixer is switched on: its first sound must
    // be made again, late from its first frame on, or it falls back in its first moments.
    func testNextSongReadyBeforeTheMixerIsSwitchedOn() async throws {
        let app = AppModel(arguments: ["-FakePlex"], cacheFolder: folder)
        let player = PlayerModel(app: app, listening: ListeningModel(app: app))
        for start in [0.0, 0.5] {          // 0.5: a late join
            model.levels = .flat
            let asset = AVURLAsset(url: url)
            let track = try await asset.loadTracks(withMediaType: .audio)[0]
            let item = AVPlayerItem(asset: asset)
            item.audioMix = try XCTUnwrap(EQTap.makeMix(for: track, token: token, continuesPreviousAudio: true))
            let spare = AVQueuePlayer(playerItem: item)
            spare.volume = 0
            for _ in 0..<200 where item.status != .readyToPlay { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(item.status, .readyToPlay)
            _ = await player.primeSpare(spare, token: token, at: start)
            XCTAssertEqual(told(at: start), 0)
            XCTAssertFalse(StemShared.shared.wouldFallBack(item: token, at: start))
            // Getting ready does not always run the tap: play a moment, so that sound certainly was made on time.
            spare.play()
            for _ in 0..<200 where spare.currentTime().seconds < start + 0.2 { try await Task.sleep(for: .milliseconds(20)) }
            spare.pause()
            model.levels = .noVoice
            XCTAssertTrue(StemShared.shared.wouldFallBack(item: token, at: start), "no sound was ready before the switch")
            let made = await player.primeSpare(spare, token: token, at: start)
            print("MIXERDELAY lined up before the switch, start=\(start): made again=\(made) told=\(told(at: start))")
            XCTAssertTrue(made)
            XCTAssertEqual(told(at: start), window)
            XCTAssertEqual(spare.currentTime().seconds, start, accuracy: 0.001)
            // Played on, it stays that late: no second change.
            spare.play()
            for _ in 0..<200 where spare.currentTime().seconds < start + 1 { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(told(at: start), window)
            XCTAssertEqual(told(at: start + 0.9), window)
            spare.pause()
            spare.removeAllItems()
        }
    }

    // The note's own rules.
    func testDelayNote() {
        var note = StemDelayNote(token: 1, rate: rate, window: window)
        XCTAssertEqual(note.late(at: 0, wanted: true), window, "nothing made yet: it will run through the mixer")
        XCTAssertEqual(note.late(at: 0, wanted: false), 0)
        note.add(start: 0, frames: 1000, late: 0, continuous: false)
        note.add(start: 1000, frames: 1000, late: window, continuous: true)
        XCTAssertEqual(note.late(at: 999, wanted: true), 0)
        XCTAssertEqual(note.late(at: 1000, wanted: false), window)
        XCTAssertEqual(note.late(at: 90_000, wanted: false), window, "switched off: it stays late")
        note.add(start: 500, frames: 1000, late: 0, continuous: false)          // a jump
        XCTAssertEqual(note.late(at: 500, wanted: true), 0)
        XCTAssertEqual(note.late(at: 1500, wanted: true), window)
        XCTAssertEqual(note.late(at: 1500, wanted: false), 0)
        note.window = 0
        XCTAssertEqual(note.late(at: 90_000, wanted: true), 0, "the mixer cannot run on this item")
    }

    // Suspect (a): the song stays late after the mixer is switched off, and the hand-over must know that.
    func testMixerSwitchedOffMidSong() async throws {
        model.levels = .noVoice
        let out = try await render(flipAt: 3) { self.model.levels = .flat }
        let heard = heardDelay(out, at: 11)
        print("MIXERDELAY switched off mid-song: heard=\(heard ?? -1) told=\(toldDelay)")
        XCTAssertEqual(heard, window)
        XCTAssertEqual(toldDelay, window, "the hand-over is told the wrong delay")
    }

    func testStageSwitchedOffMidSong() async throws {
        StemShared.shared.setStage(on: true, layout: .around, lean: false)
        let out = try await render(flipAt: 3) { StemShared.shared.setStage(on: false, layout: .around, lean: false) }
        let heard = heardDelay(out, at: 11)
        print("MIXERDELAY stage off mid-song: heard=\(heard ?? -1) told=\(toldDelay)")
        XCTAssertEqual(heard, window)
        XCTAssertEqual(toldDelay, window, "the hand-over is told the wrong delay")
    }

    // Karaoke adds no delay, so switching it cannot put a hand-over out of step.
    func testKaraokeSwitchedOnMidSongAddsNoDelay() async throws {
        let frames = song.count
        let voice = UnsafeMutablePointer<Int16>.allocate(capacity: frames * 2)
        voice.initialize(repeating: 0, count: frames * 2)      // a silent voice: the song itself must come out
        VoiceShared.shared.setItem(token: token, offsetSeconds: 0, notBeforeSeconds: 0)
        VoiceShared.shared.setVoice(voice, frames: frames, channels: 2, rate: rate, lag: 0)?.deallocate()
        let out = try await render(flipAt: 3) { VoiceShared.shared.setGains(a: 1, b: -1) }
        XCTAssertEqual(heardDelay(out, at: 2), 0)
        XCTAssertEqual(heardDelay(out, at: 11), 0)
        XCTAssertEqual(toldDelay, 0)
    }
}
