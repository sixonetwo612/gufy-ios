import XCTest
import AVFoundation
import Synchronization
@testable import GufyPlayer

// What really comes out of the app's own audio tap, for a song that is reached through a joined file (AutoMix or a
// gapless join). The "voice" is the song itself, so a karaoke that is lined up to the frame leaves silence: one
// frame off and the noise used here would be loud. The stem masks say "all voice", so voice at 0 leaves silence too.
final class TapSoundTests: XCTestCase {
    private var folder: URL!
    private let rate = 44100
    private let token = 987_654
    private let songFrames = 12 * 44100
    private var ints: [Int16] = []           // the song, the same on both sides
    private var flat: FlatBlendFile.Result!
    private var blendSound: [Float] = []     // the joined file's own sound

    override func setUpWithError() throws {
        // Other tests share this app's one equalizer and crossfeed and may have left them on.
        EQShared.shared.publish(filters: [], preampDB: 0)
        crossfeedAmountBits.store(Float(0).bitPattern, ordering: .relaxed)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tapsound-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var x: UInt32 = 7
        ints = (0..<songFrames).map { _ in
            x = x &* 1_664_525 &+ 1_013_904_223
            return Int16(truncatingIfNeeded: Int(x >> 16) % 16000 - 8000)
        }
        let song = try write(ints.map { Float($0) / 32768 }, rate: Double(rate), name: "song.wav")
        // The blend: 2.5 s of another tune at 48 kHz, then the song from its second 3.2.
        let tone = (0..<120_000).map { Float(0.3 * sin(2 * Double.pi * 330 * Double($0) / 48000)) }
        let blend = try write(tone, rate: 48000, name: "blend.wav")
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 120_000, incomingFrom: 3.2, rate: 48000)
        flat = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: folder.appendingPathComponent("flat.wav"))
        let file = try AVAudioFile(forReading: flat.url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        blendSound = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    override func tearDownWithError() throws {
        VoiceShared.shared.setVoice(nil, frames: 0, channels: 0, rate: 0, lag: 0)?.deallocate()
        VoiceShared.shared.setItem(token: 0, offsetSeconds: 0, notBeforeSeconds: 0)
        VoiceShared.shared.setGains(a: 1, b: 0)
        StemShared.shared.setItem(token: 0)
        StemShared.shared.setLevels(.flat)
        StemShared.shared.setStage(on: false, layout: .around, lean: false)
        try? FileManager.default.removeItem(at: folder)
    }

    private func write(_ samples: [Float], rate: Double, name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for c in 0..<2 { for n in 0..<samples.count { buffer.floatChannelData![c][n] = samples[n] } }
        try file.write(from: buffer)
        return url
    }

    // The joined file through the app's tap, from `start` seconds on. The left side.
    private func render(from start: Double = 0) async throws -> [Float] {
        let asset = AVURLAsset(url: flat.url)
        let track = try await asset.loadTracks(withMediaType: .audio)[0]
        let mix = try XCTUnwrap(EQTap.makeMix(for: track, token: token, continuesPreviousAudio: true))
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false])
        output.audioMix = mix
        reader.add(output)
        if start > 0 {
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: CMTimeScale(rate)), duration: .positiveInfinity)
        }
        XCTAssertTrue(reader.startReading())
        var all: [Float] = []
        while let piece = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(piece) else { continue }
            var bytes = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count * 4, destination: &bytes)
            for n in stride(from: 0, to: bytes.count, by: 2) { all.append(bytes[n]) }
        }
        XCTAssertEqual(reader.status, .completed, "\(String(describing: reader.error))")
        return all
    }

    private func loudest(_ x: ArraySlice<Float>) -> Float { x.reduce(0) { max($0, abs($1)) } }

    // The second of the joined file from which the song plays alone, and what to add to get song time.
    private var alone: Double { 3.2 - flat.songOffset }

    private func startKaraoke(lag: Int = 0) {
        let voice = UnsafeMutablePointer<Int16>.allocate(capacity: songFrames * 2)
        for n in 0..<songFrames { voice[n * 2] = ints[n]; voice[n * 2 + 1] = ints[n] }
        VoiceShared.shared.setItem(token: token, offsetSeconds: flat.songOffset, notBeforeSeconds: alone)
        VoiceShared.shared.setVoice(voice, frames: songFrames, channels: 2, rate: rate, lag: lag)?.deallocate()
        VoiceShared.shared.setGains(a: 1, b: -1)
    }

    func testKaraokeAfterABlendTakesTheVoiceOutToTheFrame() async throws {
        startKaraoke()
        let out = try await render()
        XCTAssertEqual(Double(out.count), Double(flat.frames), accuracy: 8)
        // The blend itself is left alone, and it is not silent.
        for n in stride(from: 0, to: flat.blendFrames - 1, by: 13) { XCTAssertEqual(out[n], blendSound[n], accuracy: 1e-4) }
        XCTAssertGreaterThan(loudest(out[1000..<flat.blendFrames]), 0.25)
        let from = flat.blendFrames + rate / 4
        XCTAssertLessThan(loudest(out[from..<(flat.frames - 100)]), 0.001, "the voice is still there")
    }

    // The same song on a second player (an exact jump): the voice is gone there too, before it takes over.
    func testKaraokeOnTheNextItem() async throws {
        startKaraoke()
        VoiceShared.shared.setItem(token: token + 1, offsetSeconds: flat.songOffset, notBeforeSeconds: alone)
        let other = try await render(from: 5)
        XCTAssertGreaterThan(loudest(other[(rate / 4)..<(other.count - 100)]), 0.1, "another item must be left alone")
        VoiceShared.shared.setNextItem(token: token)
        let next = try await render(from: 5)
        XCTAssertLessThan(loudest(next[(rate / 4)..<(next.count - 100)]), 0.001, "the voice is still there")
        // Taking over clears the second number.
        VoiceShared.shared.setItem(token: token, offsetSeconds: flat.songOffset, notBeforeSeconds: alone)
        XCTAssertEqual(VoiceShared.shared.pointers.state.pointee.nextToken, 0)
        let after = try await render(from: 5)
        XCTAssertLessThan(loudest(after[(rate / 4)..<(after.count - 100)]), 0.001, "the voice is still there")
    }

    func testKaraokeAfterASeek() async throws {
        startKaraoke()
        let out = try await render(from: 5.4321)
        XCTAssertGreaterThan(out.count, rate)
        XCTAssertLessThan(loudest(out[(rate / 4)..<(out.count - 100)]), 0.001, "the voice is still there")
    }

    // The player's place one frame wrong: the tap hears it and puts it right within a second.
    func testKaraokeFindsTheFrameByListening() async throws {
        for lag in [-1, 1] {
            startKaraoke(lag: lag)
            let out = try await render()
            let from = flat.blendFrames + rate
            XCTAssertLessThan(loudest(out[from..<(flat.frames - 100)]), 0.001, "lag \(lag): the voice is still there")
        }
    }

    func testStemMixerWorksAfterABlend() async throws {
        let slices = songFrames / 512 + 1, bins = 1025
        let rows = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        defer { StemShared.shared.clearWindow(); rows.deallocate() }
        for i in 0..<(slices * bins) { rows[i * 3] = 0; rows[i * 3 + 1] = 0; rows[i * 3 + 2] = 255 }
        StemShared.shared.setLevels(.noVoice)
        StemShared.shared.setItem(token: token, offsetSeconds: flat.songOffset)
        StemShared.shared.setWindow(StemMaskWindow(bins: bins, current: StemMaskSpan(rows: rows, firstSlice: 0, sliceCount: slices),
                                                   firstAllowed: StemMaskWindow.firstSlice(notBefore: Int(3.2 * Double(rate)), size: 2048, hop: 512)),
                                    rate: rate)
        let out = try await render()
        for n in stride(from: 2048, to: flat.blendFrames + 2048 - 512, by: 13) {
            XCTAssertEqual(out[n], blendSound[n - 2048], accuracy: 1e-3, "blend \(n)")
        }
        XCTAssertLessThan(loudest(out[(flat.blendFrames + 3 * 2048)..<(flat.frames - 100)]), 0.002, "the voice is still there")
    }

    // A song that starts at a spot (a late join into a blend, a song loaded part way in) with the mixer in use: just as
    // late as every other song from its first buffer, never the plain sound first.
    func testStemMixerFromASpotIsJustAsLate() async throws {
        let slices = songFrames / 512 + 1, bins = 1025
        let rows = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        defer { StemShared.shared.clearWindow(); rows.deallocate() }
        for i in 0..<(slices * bins) { rows[i * 3] = 0; rows[i * 3 + 1] = 0; rows[i * 3 + 2] = 255 }
        StemShared.shared.setLevels(.noVoice)
        StemShared.shared.setItem(token: token, offsetSeconds: flat.songOffset)
        StemShared.shared.setWindow(StemMaskWindow(bins: bins, current: StemMaskSpan(rows: rows, firstSlice: 0, sliceCount: slices),
                                                   firstAllowed: StemMaskWindow.firstSlice(notBefore: Int(3.2 * Double(rate)), size: 2048, hop: 512)),
                                    rate: rate)
        let out = try await render(from: 6.25)
        XCTAssertGreaterThan(out.count, rate)
        XCTAssertEqual(loudest(out[0..<2000]), 0, accuracy: 1e-5, "the first buffer came out at once")
        XCTAssertLessThan(loudest(out[(3 * 2048)..<(out.count - 100)]), 0.002, "the voice is still there")
    }

    // The next song, pre-rolled while this one still plays: as late as the one before it, from its first frame.
    func testAnItemWithoutMasksIsJustAsLate() async throws {
        StemShared.shared.setItem(token: token + 1)
        StemShared.shared.setLevels(.noVoice)
        let out = try await render()
        XCTAssertEqual(loudest(out[0..<2000]), 0, accuracy: 1e-5)
        for n in stride(from: 2048, to: out.count - 10, by: 101) { XCTAssertEqual(out[n], blendSound[n - 2048], accuracy: 1e-3, "frame \(n)") }
    }

    // MARK: other speeds, in a real player

    // What the app's tap makes of the joined file while a real AVPlayer plays it at `speed`, between two item times:
    // the last 512 frames of each buffer (read from where Milk gets its wave), with the player's time when seen.
    @MainActor
    private func play(from: Double, to: Double, speed: Double, keepPitch: Bool) async throws -> [(sound: [Float], at: Double)] {
        let asset = AVURLAsset(url: flat.url)
        let track = try await asset.loadTracks(withMediaType: .audio)[0]
        let item = AVPlayerItem(asset: asset)
        item.audioMix = try XCTUnwrap(EQTap.makeMix(for: track, token: token, continuesPreviousAudio: true))
        item.audioTimePitchAlgorithm = keepPitch ? .timeDomain : .varispeed
        SoftFadeAudio.unity()
        let store = MilkWaveStore.shared
        let mark: Float = 2        // no sound is this loud: it says "nothing new yet"
        store.left.update(repeating: mark, count: MilkWaveStore.length)
        milkMeterWanted.store(true, ordering: .relaxed)
        defer { milkMeterWanted.store(false, ordering: .relaxed) }
        // Every tap in the app writes there, and the app's own player also resets the karaoke and mixer state when its
        // song changes: nothing else may be playing.
        try await Task.sleep(nanoseconds: 500_000_000)
        guard store.left[MilkWaveStore.length - 1] == mark else {
            XCTFail("another player is running: an earlier test left it on")
            return []
        }
        let player = AVPlayer(playerItem: item)
        player.defaultRate = Float(speed)
        _ = await player.seek(to: WholeFrameTime.time(from), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        var heard: [(sound: [Float], at: Double)] = []
        let end = Date().addingTimeInterval((to - from) / speed + 20)
        while player.currentTime().seconds < to && Date() < end {
            let piece = Array(UnsafeBufferPointer(start: store.left, count: MilkWaveStore.length))
            if !piece.contains(mark) {
                store.left.update(repeating: mark, count: MilkWaveStore.length)
                heard.append((piece, player.currentTime().seconds))
            }
            try? await Task.sleep(nanoseconds: 3_000_000)
        }
        XCTAssertEqual(Double(player.rate), speed, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(player.currentTime().seconds, to, "the player did not get there")
        player.pause()
        player.replaceCurrentItem(with: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        return heard
    }

    private let otherSpeeds: [(speed: Double, keepPitch: Bool)] = [(0.8, false), (0.8, true), (1.25, false), (1.25, true)]

    // The tap sits before the time change, so the voice comes out to the frame at any speed.
    @MainActor
    func testKaraokeAtOtherSpeeds() async throws {
        for (speed, keepPitch) in otherSpeeds {
            let name = "\(speed)x keepPitch=\(keepPitch)"
            startKaraoke()
            let start = alone + 0.2
            let out = try await play(from: start, to: start + 5, speed: speed, keepPitch: keepPitch)
            // The voice part fades in at the start: judge from a second in.
            let judged = out.filter { $0.at > start + 1 }
            XCTAssertGreaterThan(judged.count, 15, "\(name): the tap was not heard")
            XCTAssertLessThan(judged.map { loudest($0.sound[...]) }.max() ?? 1, 0.001, "\(name): the voice is still there")
            // The same listening with karaoke off hears the song.
            VoiceShared.shared.setGains(a: 1, b: 0)
            let plain = try await play(from: start, to: start + 2, speed: speed, keepPitch: keepPitch)
            XCTAssertGreaterThan(plain.map { loudest($0.sound[...]) }.max() ?? 0, 0.1, "\(name): silent without karaoke")
        }
    }

    // Where `piece` is in the joined file, looked for around `seconds`; nil when it is nowhere there.
    private func place(of piece: [Float], near seconds: Double) -> Int? {
        let lo = max(0, Int((seconds - 4) * Double(rate))), hi = min(blendSound.count - piece.count, Int((seconds + 6) * Double(rate)))
        guard lo <= hi else { return nil }
        for at in lo...hi where abs(blendSound[at] - piece[0]) < 1e-3 {
            var n = 1
            while n < piece.count && abs(blendSound[at + n] - piece[n]) < 1e-3 { n += 1 }
            if n == piece.count { return at }
        }
        return nil
    }

    // The mixer's masks are tied to song frames: with "voice" only from the song's second 6 to 8.5 and the voice off,
    // exactly that stretch is silent at any speed.
    @MainActor
    func testStemMixerAtOtherSpeeds() async throws {
        let slices = songFrames / 512 + 1, bins = 1025
        let rows = UnsafeMutablePointer<UInt8>.allocate(capacity: slices * bins * 3)
        defer { StemShared.shared.clearWindow(); rows.deallocate() }
        for slice in 0..<slices {
            let isVoice = slice * 512 >= 6 * rate && slice * 512 < 17 * rate / 2
            for bin in 0..<bins {
                let i = (slice * bins + bin) * 3
                rows[i] = 0
                rows[i + 1] = 0
                rows[i + 2] = isVoice ? 255 : 0
            }
        }
        StemShared.shared.setLevels(.noVoice)
        StemShared.shared.setItem(token: token, offsetSeconds: flat.songOffset)
        StemShared.shared.setWindow(StemMaskWindow(bins: bins, current: StemMaskSpan(rows: rows, firstSlice: 0, sliceCount: slices),
                                                   firstAllowed: StemMaskWindow.firstSlice(notBefore: Int(3.2 * Double(rate)), size: 2048, hop: 512)),
                                    rate: rate)
        for (speed, keepPitch) in otherSpeeds {
            let name = "\(speed)x keepPitch=\(keepPitch)"
            // Song seconds 4.2 to 10.2.
            let out = try await play(from: 4.2 - flat.songOffset, to: 10.2 - flat.songOffset, speed: speed, keepPitch: keepPitch)
            var audible: [Double] = []        // song seconds of the pieces that could be placed
            var silent = 0
            for piece in out {
                if loudest(piece.sound[...]) < 0.002 { silent += 1; continue }
                if let at = place(of: piece.sound, near: piece.at) { audible.append(Double(at) / Double(rate) + flat.songOffset) }
            }
            XCTAssertGreaterThan(audible.filter { $0 < 6 }.count, 3, "\(name): nothing before the gap")
            XCTAssertGreaterThan(audible.filter { $0 > 8.5 }.count, 3, "\(name): nothing after the gap")
            XCTAssertGreaterThan(silent, 10, "\(name): no gap")
            XCTAssertEqual(audible.filter { $0 > 6.1 && $0 < 8.4 }, [], "\(name): the voice is in the wrong place")
        }
    }

    func testFlatMixerLeavesTheSoundAlone() async throws {
        StemShared.shared.setItem(token: token)
        let out = try await render()
        for n in stride(from: 0, to: out.count - 10, by: 101) { XCTAssertEqual(out[n], blendSound[n], accuracy: 1e-5, "frame \(n)") }
    }
}
