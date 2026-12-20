import XCTest
@testable import GufyPlayer

// The karaoke maths (VoiceStage.process) on plain arrays: no audio, no phone.
final class VoiceStageTests: XCTestCase {
    private let scale: Float = 1.0 / 32767.0

    // A made-up voice: `frames` frames of `channels` interleaved values.
    private func makeVoice(frames: Int, channels: Int) -> [Int16] {
        var out = [Int16]()
        for i in 0..<(frames * channels) {
            out.append(Int16((i * 7919) % 20000 - 10000))
        }
        return out
    }

    // A ramp that is already settled on these gains.
    private func settled(a: Float, b: Float) -> VoiceRamp {
        return VoiceRamp(a: a, b: b, targetA: a, targetB: b, stepA: 0, stepB: 0, remaining: 0)
    }

    // Runs VoiceStage.process on copies of `song` (one array per channel) and returns the result.
    private func run(song: [[Float]], voice: [Int16], voiceChannels: Int, start: Int = 0, notBefore: Int = 0,
                     lag: Int = 0, ramp: inout VoiceRamp) -> [[Float]] {
        var channels = song
        let frames = song[0].count
        let voiceFrames = voice.count / voiceChannels
        let pointers = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: channels.count)
        var buffers: [UnsafeMutablePointer<Float>] = []
        for (i, channel) in channels.enumerated() {
            let buffer = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            buffer.initialize(from: channel, count: frames)
            buffers.append(buffer)
            pointers[i] = buffer
        }
        voice.withUnsafeBufferPointer { v in
            withUnsafeMutablePointer(to: &ramp) { r in
                VoiceStage.process(song: UnsafePointer(pointers), songChannels: channels.count, frames: frames,
                                   voice: v.baseAddress!, voiceFrames: voiceFrames, voiceChannels: voiceChannels,
                                   startFrame: start, notBefore: notBefore, lag: lag, ramp: r)
            }
        }
        for i in 0..<channels.count {
            channels[i] = Array(UnsafeBufferPointer(start: buffers[i], count: frames))
            buffers[i].deallocate()
        }
        pointers.deallocate()
        return channels
    }

    private func songFrom(voice: [Int16], channels: Int, frames: Int, lag: Int = 0) -> [[Float]] {
        var song = [[Float]](repeating: [Float](repeating: 0, count: frames), count: channels)
        let voiceFrames = voice.count / channels
        for f in 0..<frames {
            let at = f + lag
            if at < 0 || at >= voiceFrames { continue }
            for c in 0..<channels { song[c][f] = Float(voice[at * channels + c]) * scale }
        }
        return song
    }

    func testLagZeroCancelsExactly() {
        let voice = makeVoice(frames: 1000, channels: 2)
        let song = songFrom(voice: voice, channels: 2, frames: 1000)
        var ramp = settled(a: 1, b: -1)
        let out = run(song: song, voice: voice, voiceChannels: 2, ramp: &ramp)
        for c in 0..<2 { XCTAssertEqual(out[c].map { abs($0) }.max() ?? 1, 0) }
    }

    func testVoiceLevelHalfKeepsHalfTheVoice() {
        let voice = makeVoice(frames: 500, channels: 1)
        let song = songFrom(voice: voice, channels: 1, frames: 500)
        let g = VoiceStage.gains(mode: .karaoke, voiceLevel: 0.5)
        var ramp = settled(a: g.a, b: g.b)
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        for f in 0..<500 {
            XCTAssertEqual(out[0][f], 0.5 * Float(voice[f]) * scale, accuracy: 1e-6)
        }
    }

    func testVoiceOnlyPlaysTheVoice() {
        let voice = makeVoice(frames: 300, channels: 1)
        let song = [[Float]](repeating: [Float](repeating: 0.7, count: 300), count: 1)
        let g = VoiceStage.gains(mode: .voiceOnly, voiceLevel: 0)
        var ramp = settled(a: g.a, b: g.b)
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        for f in 0..<300 {
            XCTAssertEqual(out[0][f], Float(voice[f]) * scale, accuracy: 1e-6)
        }
    }

    func testGainsForEachMode() {
        XCTAssertEqual(VoiceStage.gains(mode: .normal, voiceLevel: 1).a, 1)
        XCTAssertEqual(VoiceStage.gains(mode: .normal, voiceLevel: 1).b, 0)
        XCTAssertEqual(VoiceStage.gains(mode: .karaoke, voiceLevel: 0).b, -1)
        XCTAssertEqual(VoiceStage.gains(mode: .karaoke, voiceLevel: 1).b, 0)
        XCTAssertEqual(VoiceStage.gains(mode: .voiceOnly, voiceLevel: 0.3).a, 0)
        XCTAssertEqual(VoiceStage.gains(mode: .voiceOnly, voiceLevel: 0.3).b, 1)
    }

    // Normal to Karaoke: the voice part moves in a straight line over 4800 frames.
    func testRampShapeOver4800Frames() {
        let frames = 6000
        let voice = [Int16](repeating: 32767, count: frames)
        let song = [[Float]](repeating: [Float](repeating: 0, count: frames), count: 1)
        var ramp = VoiceRamp()
        ramp.retarget(a: 1, b: -1)
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        XCTAssertEqual(out[0][0], -1.0 / 4800.0, accuracy: 1e-6)
        XCTAssertEqual(out[0][2399], -2400.0 / 4800.0, accuracy: 1e-3)
        XCTAssertEqual(out[0][4799], -1, accuracy: 1e-6)
        XCTAssertEqual(out[0][4800], -1, accuracy: 1e-6)
        XCTAssertEqual(out[0][5999], -1, accuracy: 1e-6)
        for f in 1..<4800 { XCTAssertLessThan(out[0][f], out[0][f - 1]) }
        XCTAssertEqual(ramp.remaining, 0)
    }

    // The ramp carries on across buffers.
    func testRampContinuesInTheNextBuffer() {
        let voice = [Int16](repeating: 32767, count: 4000)
        let song = [[Float]](repeating: [Float](repeating: 0, count: 2000), count: 1)
        var ramp = VoiceRamp()
        ramp.retarget(a: 1, b: -1)
        _ = run(song: song, voice: voice, voiceChannels: 1, start: 0, ramp: &ramp)
        let out = run(song: song, voice: voice, voiceChannels: 1, start: 2000, ramp: &ramp)
        XCTAssertEqual(out[0][0], -2001.0 / 4800.0, accuracy: 1e-3)
    }

    // After a seek the voice part fades in from nothing; the song part is right at once.
    func testRestartFadesTheVoiceIn() {
        let voice = [Int16](repeating: 32767, count: 6000)
        let song = [[Float]](repeating: [Float](repeating: 0.25, count: 6000), count: 1)
        var ramp = settled(a: 0, b: 1)
        ramp.restart()
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        XCTAssertEqual(out[0][0], 1.0 / 4800.0, accuracy: 1e-6)
        XCTAssertEqual(out[0][5999], 1, accuracy: 1e-6)
    }

    func testFramesPastTheVoiceEndAreLeftAlone() {
        let voice = makeVoice(frames: 100, channels: 1)
        var song = songFrom(voice: voice, channels: 1, frames: 200)
        for f in 100..<200 { song[0][f] = 0.3 }
        var ramp = settled(a: 1, b: -1)
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        for f in 0..<100 { XCTAssertEqual(out[0][f], 0) }
        for f in 100..<200 { XCTAssertEqual(out[0][f], 0.3) }
    }

    func testNegativePositionsGetNoVoice() {
        let voice = makeVoice(frames: 300, channels: 1)
        var song = songFrom(voice: voice, channels: 1, frames: 100)
        for f in 0..<100 { song[0][f] = 0.2 }
        var ramp = settled(a: 1, b: -1)
        // The buffer starts at song frame -50: its first 50 frames are before the voice begins.
        let out = run(song: song, voice: voice, voiceChannels: 1, start: -50, ramp: &ramp)
        for f in 0..<50 { XCTAssertEqual(out[0][f], 0.2) }
        for f in 50..<100 {
            XCTAssertEqual(out[0][f], 0.2 - Float(voice[f - 50]) * scale, accuracy: 1e-6)
        }
    }

    func testLagPlusAndMinusFive() {
        for lag in [5, -5] {
            let voice = makeVoice(frames: 400, channels: 1)
            let song = songFrom(voice: voice, channels: 1, frames: 300, lag: lag)
            var ramp = settled(a: 1, b: -1)
            let out = run(song: song, voice: voice, voiceChannels: 1, lag: lag, ramp: &ramp)
            for f in 0..<300 { XCTAssertEqual(out[0][f], 0, "lag \(lag) frame \(f)") }
            // With the wrong lag it would not cancel.
            var other = settled(a: 1, b: -1)
            let wrong = run(song: song, voice: voice, voiceChannels: 1, lag: 0, ramp: &other)
            XCTAssertGreaterThan(wrong[0].map { abs($0) }.max() ?? 0, 0.01)
        }
    }

    func testMonoVoiceOnStereoSongUsesTheSameVoiceOnBothSides() {
        let voice = makeVoice(frames: 200, channels: 1)
        let one = songFrom(voice: voice, channels: 1, frames: 200)
        let song = [one[0], one[0]]
        var ramp = settled(a: 1, b: -1)
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        for c in 0..<2 { XCTAssertEqual(out[c].map { abs($0) }.max() ?? 1, 0) }
    }

    func testStereoVoiceOnMonoSongUsesTheAverage() {
        let voice = makeVoice(frames: 200, channels: 2)
        var mono = [Float](repeating: 0, count: 200)
        for f in 0..<200 {
            mono[f] = (Float(voice[f * 2]) + Float(voice[f * 2 + 1])) / 2 * scale
        }
        var ramp = settled(a: 1, b: -1)
        let out = run(song: [mono], voice: voice, voiceChannels: 2, ramp: &ramp)
        XCTAssertLessThan(out[0].map { abs($0) }.max() ?? 1, 1e-6)
    }

    func testStereoVoiceOnStereoSongKeepsChannelsApart() {
        let voice = makeVoice(frames: 200, channels: 2)
        var left = [Float](repeating: 0, count: 200)
        let right = [Float](repeating: 0, count: 200)
        for f in 0..<200 { left[f] = Float(voice[f * 2]) * scale }
        var ramp = settled(a: 1, b: -1)
        let out = run(song: [left, right], voice: voice, voiceChannels: 2, ramp: &ramp)
        XCTAssertEqual(out[0].map { abs($0) }.max() ?? 1, 0)
        // The right channel had no song, so it now holds minus the right voice.
        XCTAssertEqual(out[1][3], -Float(voice[7]) * scale, accuracy: 1e-6)
    }

    // An AutoMix blend item: the song's own audio starts at item frame `notBefore`; song frame = item frame + offset.
    func testCompositionStartOffset() {
        let voice = makeVoice(frames: 1000, channels: 1)
        let offsetFrames = 300      // song frame = item frame + 300
        let notBefore = 200         // the item's first 200 frames are the other song
        let song = [[Float]](repeating: [Float](repeating: 0.4, count: 400), count: 1)
        var ramp = settled(a: 1, b: -1)
        // The tap hands over the song position (item frame + offset) as the start frame.
        let out = run(song: song, voice: voice, voiceChannels: 1, start: offsetFrames,
                      notBefore: offsetFrames + notBefore, ramp: &ramp)
        for f in 0..<notBefore { XCTAssertEqual(out[0][f], 0.4) }
        // After the blend the voice eases in over 4800 frames (0 at the first frame, then a straight line).
        for f in notBefore..<400 {
            let entry = Float(f - notBefore) / Float(VoiceStage.rampFrames)
            XCTAssertEqual(out[0][f], 0.4 - Float(voice[offsetFrames + f]) * scale * entry, accuracy: 1e-6)
        }
        XCTAssertEqual(out[0][notBefore], 0.4, accuracy: 1e-6)
    }

    func testNormalModeChangesNothing() {
        let voice = makeVoice(frames: 100, channels: 1)
        let song = [[Float]](repeating: [Float](repeating: 0.5, count: 100), count: 1)
        var ramp = VoiceRamp()
        let out = run(song: song, voice: voice, voiceChannels: 1, ramp: &ramp)
        XCTAssertEqual(out[0], song[0])
    }

    func testResolveStart() {
        XCTAssertEqual(VoiceStage.resolveStart(reported: 1000, expected: 1001).start, 1001)
        XCTAssertTrue(VoiceStage.resolveStart(reported: 1000, expected: 1001).continuous)
        XCTAssertEqual(VoiceStage.resolveStart(reported: 5000, expected: 1001).start, 5000)
        XCTAssertFalse(VoiceStage.resolveStart(reported: 5000, expected: 1001).continuous)
        XCTAssertFalse(VoiceStage.resolveStart(reported: 0, expected: nil).continuous)
    }

    func testWholeFrameTimes() {
        for seconds in [5.3217, 2.7183, 0.0049, 199.999] {
            let time = WholeFrameTime.time(seconds)
            XCTAssertEqual(time.seconds, seconds, accuracy: 1.0 / 590)
            XCTAssertEqual(time.seconds, WholeFrameTime.seconds(seconds), accuracy: 1e-12)
            for rate in [44100, 48000, 88200, 96000] { XCTAssertEqual(time.value * Int64(rate) % Int64(time.timescale), 0) }
        }
        XCTAssertEqual(WholeFrameTime.time(-1).value, 0)
        XCTAssertEqual(WholeFrameTime.time(.nan).value, 0)
    }

    // A dull voice (as real singing) under louder music, `off` frames away from where the player says it is.
    // Returns the correction after each buffer of 4096 frames.
    private func nudges(off: Int, seconds: Double, voiceLevel: Float = 0.1, seed: UInt64 = 1) -> [Int] {
        var x = seed &* 0x9E37_79B9_7F4A_7C15
        func noise() -> Float {
            x ^= x << 13; x ^= x >> 7; x ^= x << 17
            return Float(x >> 40) / Float(1 << 23) - 1
        }
        let total = Int(seconds * 44100) + 100
        var voice = [Int16](), song = [Float]()
        var v: Float = 0, m: Float = 0
        for _ in 0..<total {
            v = 0.7 * v + 0.3 * noise(); m = 0.7 * m + 0.3 * noise()
            voice.append(Int16(v * voiceLevel * 32767))
            song.append(m * 0.4)
        }
        for n in 20..<(total - 20) { song[n] += Float(voice[n + off]) / 32767 }
        var nudge = VoiceNudge(), out = [Int]()
        for at in stride(from: 4096, to: total - 4200, by: 4096) {
            song.withUnsafeBufferPointer { s in
                voice.withUnsafeBufferPointer { v in
                    nudge.listen(song: s.baseAddress! + at, songChannels: 2, count: 4096, voice: v.baseAddress!,
                                 voiceFrames: total, voiceChannels: 1, at: at)
                }
            }
            out.append(nudge.frames)
        }
        return out
    }

    func testNudgeFindsTheFrame() {
        for off in -1...1 {
            for seed in 1...5 {
                let found = nudges(off: off, seconds: 8, seed: UInt64(seed))
                XCTAssertTrue(found.dropFirst(22).allSatisfy { $0 == off }, "off \(off) seed \(seed): \(found)")
            }
        }
        // One frame off with a voice as loud as the music: right within a second.
        XCTAssertTrue(nudges(off: -1, seconds: 4, voiceLevel: 0.4).dropFirst(11).allSatisfy { $0 == -1 })
    }

    func testNudgeStaysPutWhenRightOrSilent() {
        for seed in 1...5 { XCTAssertTrue(nudges(off: 0, seconds: 30, seed: UInt64(seed)).allSatisfy { $0 == 0 }, "seed \(seed)") }
        XCTAssertTrue(nudges(off: 1, seconds: 10, voiceLevel: 0).allSatisfy { $0 == 0 })
    }
}
