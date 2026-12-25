import XCTest
import AVFoundation
import Accelerate
import MediaToolbox
@testable import GufyPlayer

// Karaoke and the stem mixer trust one number: the place in the song that the player reports with every piece of
// sound it hands to the audio tap. Here a real player plays real files, a tap writes down the sound and the
// reported place, and the sound is then searched for in the whole song. Every jump must land on the exact frame.
// A tap put on mid-song may be one frame off: VoiceNudge finds that by listening.
final class TapPositionTests: XCTestCase {
    // What the test's own tap writes down. Raw memory, as the audio thread may not allocate.
    struct Probe {
        static let maxPieces = 4096
        static let maxFrames = 44100 * 8
        var rate = 0.0
        var channels = 0
        var pieces = 0
        var frames = 0
        let starts = UnsafeMutablePointer<Double>.allocate(capacity: Probe.maxPieces)     // reported, in seconds
        let counts = UnsafeMutablePointer<Int>.allocate(capacity: Probe.maxPieces)
        let sound = UnsafeMutablePointer<Float>.allocate(capacity: Probe.maxFrames)       // both channels' average
        func free() { starts.deallocate(); counts.deallocate(); sound.deallocate() }
    }

    private func makeMix(_ track: AVAssetTrack, probe: UnsafeMutablePointer<Probe>) throws -> AVAudioMix {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: UnsafeMutableRawPointer(probe),
            init: { _, info, storage in storage.pointee = info },
            finalize: { _ in },
            prepare: { tap, _, format in
                let p = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: Probe.self)
                p.pointee.rate = format.pointee.mSampleRate
                p.pointee.channels = Int(format.pointee.mChannelsPerFrame)
            },
            unprepare: { _ in },
            process: { tap, frames, _, list, framesOut, flagsOut in
                var range = CMTimeRange()
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, &range, framesOut) == noErr else { return }
                let p = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: Probe.self)
                let count = Int(framesOut.pointee)
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                guard count > 0, range.start.isValid, p.pointee.pieces < Probe.maxPieces,
                      p.pointee.frames + count <= Probe.maxFrames, buffers.count > 0,
                      let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                      let right = buffers[buffers.count - 1].mData?.assumingMemoryBound(to: Float.self) else { return }
                p.pointee.starts[p.pointee.pieces] = range.start.seconds
                p.pointee.counts[p.pointee.pieces] = count
                for i in 0..<count { p.pointee.sound[p.pointee.frames + i] = (left[i] + right[i]) / 2 }
                p.pointee.pieces += 1
                p.pointee.frames += count
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
        XCTAssertEqual(status, noErr)
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = try XCTUnwrap(tap)
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }

    private func resource(_ name: String, _ ext: String) throws -> URL {
        let bundle = Bundle(for: TapPositionTests.self)
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        if let all = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
           let url = all.first(where: { $0.deletingPathExtension().lastPathComponent == name }) { return url }
        throw XCTSkip("missing resource \(name).\(ext)")
    }

    // The whole song as one channel, read by SongReader (what karaoke lines the voice up with).
    private func truth(_ url: URL) async throws -> (samples: [Float], rate: Int) {
        let file = try AVAudioFile(forReading: url)
        let length = Int(file.length)
        var count = length
        while count > 44100 {
            if let piece = await SongReader.mono(file: url, start: 0, frames: count) { return (piece.samples, piece.rate) }
            count -= 1000   // the file's own length can be a little more than what can be read
        }
        throw XCTSkip("could not read \(url.lastPathComponent)")
    }

    // Where `piece` sits in `song`, as frames after `start`; nil when it is nowhere near.
    private func offset(of piece: [Float], in song: [Float], start: Int, reach: Int = 12_000) -> Int? {
        let n = min(piece.count, 8192)
        let lo = max(0, start - reach), hi = min(song.count - n, start + reach)
        guard n > 0, hi >= lo else { return nil }
        var energy: Float = 0
        vDSP_svesq(piece, 1, &energy, vDSP_Length(n))
        var best = -Float.greatestFiniteMagnitude
        var bestAt = lo
        song.withUnsafeBufferPointer { s in
            for at in lo...hi {
                var dot: Float = 0, power: Float = 0
                vDSP_dotpr(s.baseAddress! + at, 1, piece, 1, &dot, vDSP_Length(n))
                vDSP_svesq(s.baseAddress! + at, 1, &power, vDSP_Length(n))
                let score = 2 * dot - power
                if score > best { best = score; bestAt = at }
            }
        }
        return best >= 0.5 * energy ? bestAt - start : nil
    }

    @MainActor
    private func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    // Plays the file (from the start, then after a jump) and checks every unbroken run of sound.
    // `lateMix`: the tap is put on after the song has been playing for a moment, as the app often does.
    @MainActor
    private func check(_ kind: String, _ url: URL, precise: Bool = true, lateMix: Bool = false, mustFit: Bool = true) async throws {
        let song = try await truth(url)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: precise])
        let item = AVPlayerItem(asset: asset)
        let found = try await asset.loadTracks(withMediaType: .audio).first
        let track = try XCTUnwrap(found)
        let probe = UnsafeMutablePointer<Probe>.allocate(capacity: 1)
        probe.initialize(to: Probe())
        let mix = try makeMix(track, probe: probe)
        if !lateMix { item.audioMix = mix }
        let player = AVPlayer(playerItem: item)
        player.play()
        if lateMix {
            await wait(10) { player.currentTime().seconds > 0.5 }
            item.audioMix = mix
        }
        await wait(15) { probe.pointee.frames > 44100 }
        let jumpTo = 5.3217
        _ = await player.seek(to: WholeFrameTime.time(jumpTo), toleranceBefore: .zero, toleranceAfter: .zero)
        let before = probe.pointee.frames
        await wait(15) { probe.pointee.frames > before + 44100 }
        // A jump the way the app does it: no tolerance given, so the player may land nearby.
        _ = await player.seek(to: WholeFrameTime.time(2.7183))
        let again = probe.pointee.frames
        await wait(15) { probe.pointee.frames > again + 44100 }
        player.pause()
        player.replaceCurrentItem(with: nil)
        await wait(0.5)

        // Runs: pieces that follow each other by the reported time.
        let rate = probe.pointee.rate
        print("TAPPOS|\(kind)|precise=\(precise)|late=\(lateMix)|tapRate=\(rate)|fileRate=\(song.rate)|ch=\(probe.pointee.channels)|pieces=\(probe.pointee.pieces)|frames=\(probe.pointee.frames)")
        var runs: [(start: Int, from: Int, count: Int, drift: Int, piece: Int)] = []
        var at = 0
        for i in 0..<probe.pointee.pieces {
            let start = Int((probe.pointee.starts[i] * rate).rounded())
            let count = probe.pointee.counts[i]
            if let last = runs.last, abs(start - (last.start + last.count)) <= 2 {
                runs[runs.count - 1].count += count
                runs[runs.count - 1].drift = max(last.drift, abs(start - (last.start + last.count)))
            } else {
                runs.append((start, at, count, 0, i))
            }
            at += count
        }
        var checked = 0
        for run in runs {
            guard run.count >= 12_288 else {
                print("TAPPOS|\(kind)|short run start=\(run.start) count=\(run.count)")
                continue
            }
            // Skip the run's first 4096 frames: a decoder may need a moment after a jump.
            let piece = Array(UnsafeBufferPointer(start: probe.pointee.sound + run.from + 4096, count: 8192))
            let off = offset(of: piece, in: song.samples, start: run.start + 4096)
            print("TAPPOS|\(kind)|exact=\(probe.pointee.starts[run.piece] * rate)|run start=\(run.start) count=\(run.count) drift=\(run.drift) off=\(off.map(String.init) ?? "none")")
            checked += 1
            if mustFit {
                XCTAssertEqual(Int(rate), song.rate, "\(kind): the tap runs at another rate than the file")
                XCTAssertLessThanOrEqual(abs(off ?? 99_999), lateMix && checked == 1 ? 1 : 0, "\(kind): the reported place is wrong")
            }
        }
        XCTAssertGreaterThan(checked, 0, "\(kind): the tap heard nothing")
        // The probe stays allocated: a late callback may still write to it.
    }

    @MainActor
    func testWAVAndFLAC() async throws {
        try await check("wav", try resource("decodetiming_orig", "wav"))
        try await check("flac", try resource("decodetiming_flac", "flac"))
        try await check("flac", try resource("decodetiming_flac", "flac"), lateMix: true)
    }

    @MainActor
    func testMP3() async throws {
        for name in ["cbr", "vbr", "xing", "pipe"] {
            try await check("mp3_\(name)", try resource("decodetiming_mp3_\(name)", "mp3"))
        }
        try await check("mp3_xing", try resource("decodetiming_mp3_xing", "mp3"), lateMix: true)
    }

    @MainActor
    func testM4A() async throws {
        try await check("m4a", try resource("decodetiming_m4a", "m4a"))
    }

    // A song that plays while it downloads is opened without exact timing. Only printed.
    @MainActor
    func testWithoutExactTimingPrintsOnly() async throws {
        try await check("flac", try resource("decodetiming_flac", "flac"), precise: false, mustFit: false)
        try await check("mp3_vbr", try resource("decodetiming_mp3_vbr", "mp3"), precise: false, mustFit: false)
        try await check("mp3_xing", try resource("decodetiming_mp3_xing", "mp3"), precise: false, mustFit: false)
    }
}
