import Foundation
import AVFoundation

// Makes the short join for a gapless song change on the phone: the outgoing song's last
// `GaplessPlan.tailSeconds` up to its last sound, as a WAV at the incoming song's sample rate.
// Played through the AutoMix hand-over (FlatBlendFile adds the incoming song after it), so both
// players play the same audio during the hand-over and nothing is heard.
enum GaplessJoinMaker {
    struct Report: Equatable {
        let cutOutMs: Int    // silence removed from the end of the outgoing song
        let cutInMs: Int     // silence removed from the start of the incoming song
        let makeMs: Int      // how long making the join took
        var fadeMs: Int = 0  // crossfade length (0 = a plain gapless join)
    }

    enum Failure: Error { case unreadable, tooShort, badRead, badPiece, badConvert }

    // Blocking work: call it off the main thread (OffMain.run).
    // Reads the last `GaplessPlan.scanSeconds` of `out` and the first `scanSeconds` of `incoming` (AVAudioFile),
    // finds the edges with GaplessPlan (trim false = nothing cut), and writes the join with BlendWAV.make +
    // BlendFiles.write. The returned blend has `edges` nil (no alignment is needed: the audio is the song's own).
    // Throws when a file cannot be read or the outgoing song is shorter than the tail.
    // `fade` (seconds, from CrossfadeRules.seconds) > 0 makes a crossfaded join (CrossfadePlan); 0 = gapless.
    // If the fade cannot be made (songs too short, incoming read fails), it falls back to the gapless join.
    static func make(out: URL, incoming: URL, trim: Bool, fade: Double = 0) throws -> (blend: MadeBlend, report: Report) {
        let started = Date()
        let fileA: AVAudioFile
        let fileB: AVAudioFile
        do {
            fileA = try AVAudioFile(forReading: out)
            fileB = try AVAudioFile(forReading: incoming)
        } catch { throw error }
        let rateA = fileA.processingFormat.sampleRate
        let rateB = fileB.processingFormat.sampleRate
        let totalA = Int(fileA.length)
        let totalB = Int(fileB.length)
        guard rateA > 0, rateB > 0, totalA > 0, totalB > 0 else { throw Failure.unreadable }

        // The end of song A: scan its last 30 s for the last sound.
        let scanA = min(totalA, Int((GaplessPlan.scanSeconds * rateA).rounded()))
        let tailStart = totalA - scanA
        let tailChannels = try read(fileA, from: tailStart, count: scanA)
        let endA = GaplessPlan.endFrame(tail: mono(tailChannels), tailStart: tailStart, total: totalA,
                                        rate: rateA, trim: trim)

        // The start of song B: scan its first 30 s for the first sound.
        let scanB = min(totalB, Int((GaplessPlan.scanSeconds * rateB).rounded()))
        let headChannels = try read(fileB, from: 0, count: scanB)
        let startB = GaplessPlan.startFrame(head: mono(headChannels), rate: rateB, trim: trim)

        // The join: A's frames just before its end, as stereo.
        let tailFramesA = Int((GaplessPlan.tailSeconds * rateA).rounded())
        guard endA >= tailFramesA, endA <= totalA else { throw Failure.tooShort }

        // Crossfade: the incoming song's first frames (at rateB) to mix into the end of the join.
        // Any problem here means no fade: the plain gapless join is made instead.
        let fadeFramesA = fade > 0 ? Int((fade * rateA).rounded()) : 0
        let fadeFramesB = fade > 0 ? Int((fade * rateB).rounded()) : 0
        var incomingLeft: [Float] = []
        var incomingRight: [Float] = []
        var fading = false
        if fadeFramesB > 0, endA >= tailFramesA + fadeFramesA, startB + fadeFramesB <= totalB {
            let part: [[Float]]?
            if startB + fadeFramesB <= headChannels[0].count {
                part = headChannels.map { Array($0[startB..<(startB + fadeFramesB)]) }
            } else {
                part = try? read(fileB, from: startB, count: fadeFramesB)
            }
            if let part, let first = part.first, first.count == fadeFramesB {
                incomingLeft = first
                incomingRight = part.count > 1 ? part[1] : first
                fading = true
            }
        }
        let pieceFrames = tailFramesA + (fading ? fadeFramesA : 0)
        let wantFrames = Int((GaplessPlan.tailSeconds * rateB).rounded()) + (fading ? fadeFramesB : 0)
        var left: [Float]
        var right: [Float]
        // The piece is inside the scanned part unless the song is very odd; read more if needed.
        let first = endA - pieceFrames
        let piece: [[Float]]
        if first >= tailStart && endA - tailStart <= tailChannels[0].count {
            piece = tailChannels.map { Array($0[(first - tailStart)..<(endA - tailStart)]) }
        } else {
            piece = try read(fileA, from: first, count: pieceFrames)
        }
        guard let pieceLeft = piece.first, pieceLeft.count == pieceFrames else { throw Failure.badPiece }
        left = pieceLeft
        right = piece.count > 1 ? piece[1] : pieceLeft
        if rateA != rateB {
            (left, right) = try resample(left: left, right: right, from: rateA, to: rateB)
        }
        // Exactly the wanted length: cut, or pad with zeros at the end.
        if left.count > wantFrames { left.removeLast(left.count - wantFrames) }
        if right.count > wantFrames { right.removeLast(right.count - wantFrames) }
        if left.count < wantFrames { left += [Float](repeating: 0, count: wantFrames - left.count) }
        if right.count < wantFrames { right += [Float](repeating: 0, count: wantFrames - right.count) }

        // The crossfade: mix the last fadeFramesB frames with the incoming song's first frames.
        if fading {
            let at = wantFrames - fadeFramesB
            let mixedLeft = CrossfadePlan.mix(out: Array(left[at...]), incoming: incomingLeft)
            let mixedRight = CrossfadePlan.mix(out: Array(right[at...]), incoming: incomingRight)
            left.replaceSubrange(at..., with: mixedLeft)
            right.replaceSubrange(at..., with: mixedRight)
        }

        // Interleave as 32-bit float little-endian, then wrap as a WAV.
        var samples = [UInt32]()
        samples.reserveCapacity(wantFrames * 2)
        for i in 0..<wantFrames {
            samples.append(left[i].bitPattern.littleEndian)
            samples.append(right[i].bitPattern.littleEndian)
        }
        let pcm = samples.withUnsafeBytes { Data($0) }
        let wav = BlendWAV.make(pcm: pcm, rate: Int(rateB), fromFrame: 0, toFrame: wantFrames)
        let url = try BlendFiles.write(wav)

        let splice = fading
            ? CrossfadePlan.splice(endA: endA, rateA: rateA, startB: startB, rateB: rateB, fade: fade)
            : GaplessPlan.splice(endA: endA, rateA: rateA, startB: startB, rateB: rateB)
        let report = Report(cutOutMs: Int((Double(totalA - endA) / rateA * 1000).rounded()),
                            cutInMs: Int((Double(startB) / rateB * 1000).rounded()),
                            makeMs: Int((Date().timeIntervalSince(started) * 1000).rounded()),
                            fadeMs: fading ? Int((fade * 1000).rounded()) : 0)
        return (MadeBlend(splice: splice, file: url, edges: nil), report)
    }

    // Reads `count` frames from `from`, one array of samples per channel. One read can return fewer
    // frames than asked, so it reads again until it has them all (or the file ends).
    private static func read(_ file: AVAudioFile, from: Int, count: Int) throws -> [[Float]] {
        guard count > 0, from >= 0 else { throw Failure.badRead }
        let channels = Int(file.processingFormat.channelCount)
        guard channels > 0 else { throw Failure.badRead }
        file.framePosition = AVAudioFramePosition(from)
        var out = [[Float]](repeating: [], count: channels)
        for c in 0..<channels { out[c].reserveCapacity(count) }
        let chunk = 65536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)) else {
            throw Failure.badRead
        }
        var have = 0
        while have < count {
            buffer.frameLength = 0
            try file.read(into: buffer, frameCount: AVAudioFrameCount(min(chunk, count - have)))
            let got = Int(buffer.frameLength)
            guard got > 0, let data = buffer.floatChannelData else { break }
            for c in 0..<channels { out[c].append(contentsOf: UnsafeBufferPointer(start: data[c], count: got)) }
            have += got
        }
        guard have > 0 else { throw Failure.badRead }
        return out
    }

    // The mean of the channels.
    private static func mono(_ channels: [[Float]]) -> [Float] {
        guard let first = channels.first else { return [] }
        if channels.count == 1 { return first }
        var out = [Float](repeating: 0, count: first.count)
        for ch in channels { for i in 0..<min(out.count, ch.count) { out[i] += ch[i] } }
        let n = Float(channels.count)
        for i in 0..<out.count { out[i] /= n }
        return out
    }

    // Changes the sample rate of a stereo stretch with AVAudioConverter (no delay, like FlatBlendFile).
    private static func resample(left: [Float], right: [Float], from: Double, to: Double) throws -> ([Float], [Float]) {
        guard let inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: from, channels: 2, interleaved: false),
              let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: to, channels: 2, interleaved: false),
              let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let input = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(left.count)),
              let output = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(Double(left.count) * to / from) + 1024),
              let src = input.floatChannelData else { throw Failure.badConvert }
        converter.primeMethod = .normal
        input.frameLength = AVAudioFrameCount(left.count)
        for i in 0..<left.count { src[0][i] = left[i]; src[1][i] = right[i] }
        var given = false
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { _, inStatus in
            if given { inStatus.pointee = .endOfStream; return nil }
            given = true
            inStatus.pointee = .haveData
            return input
        }
        if status == .error { throw failure ?? Failure.badConvert }
        guard let dst = output.floatChannelData else { throw Failure.badConvert }
        let n = Int(output.frameLength)
        return (Array(UnsafeBufferPointer(start: dst[0], count: n)), Array(UnsafeBufferPointer(start: dst[1], count: n)))
    }
}
