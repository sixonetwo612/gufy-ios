import Foundation
import AVFoundation

// Writes the blend plus the rest of the incoming song into ONE plain WAV file (32-bit float stereo)
// at the incoming song's own sample rate. Played as an ordinary item it has no seam to stitch and no second
// track to decode, which is what made the composition pause the sound.
// The song's frames are copied untouched, and it is the short blend that is converted when the rates differ:
// karaoke takes the voice out frame for frame and the stem mixer counts frames, so both need the real song.
// Item time is the same as the composition's: 0 is the blend's first sample, `blendSeconds` is
// where the incoming song continues from `incomingFrom`.
enum FlatBlendFile {
    struct Result {
        let url: URL
        let frames: Int          // frames written in all
        let blendFrames: Int     // frames of the blend part (zero padded to the blend's length)
        let rate: Double         // the file's sample rate
        // Add to an item time to get the song's own time. A whole number of frames, so no rounding moves the voice.
        let songOffset: Double
    }

    // Songs above this rate are brought down to the blend's rate instead (a whole song at 192 kHz is half a gigabyte).
    static let highestRate = 96000.0

    // What the converter's callback can change: the frames left, and why reading stopped early.
    private final class Counter {
        var value: Int64
        var failure: Error?
        init(_ v: Int64) { value = v }
    }

    enum Failure: Error { case blendTooShort, songTooShort, songCutShort, noConverter, noBuffer }

    static let chunk: AVAudioFrameCount = 16384

    // Blocking work: call it off the main thread (OffMain.run). Writes to a temporary name and renames
    // when finished, so a half-written file is never played. Throws on any problem (disk full,
    // unreadable file); the caller then falls back to the composition.
    static func make(blend: URL, incoming: URL, splice: BlendSplice, folder: URL) throws -> Result {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let temp = folder.appendingPathComponent(id + ".partial.wav")
        let final = folder.appendingPathComponent("flat-" + id + ".wav")
        do {
            let result = try write(blend: blend, incoming: incoming, splice: splice, to: temp)
            try FileManager.default.moveItem(at: temp, to: final)
            return Result(url: final, frames: result.frames, blendFrames: result.blendFrames, rate: result.rate,
                          songOffset: result.songOffset)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    // The same, to an exact address (the tests use this).
    static func write(blend: URL, incoming: URL, splice: BlendSplice, to out: URL) throws -> Result {
        let blendFile = try AVAudioFile(forReading: blend)
        let blendRate = blendFile.processingFormat.sampleRate
        let wantedBlend = Int((splice.blendSeconds * blendRate).rounded())
        guard blendFile.length > Int64(blendRate / 2), wantedBlend > Int(blendRate / 2) else { throw Failure.blendTooShort }
        let song = try AVAudioFile(forReading: incoming)
        let inFormat = song.processingFormat
        let startFrame = AVAudioFramePosition((splice.incomingFrom * inFormat.sampleRate).rounded())
        guard startFrame >= 0, song.length - startFrame > Int64(inFormat.sampleRate) else { throw Failure.songTooShort }

        let keepsSong = inFormat.sampleRate <= highestRate && inFormat.channelCount <= 2
        let rate = keepsSong ? inFormat.sampleRate : blendRate
        let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: false)!
        // How much of the blend plays, in the file's frames.
        let blendFrames = Int((splice.blendSeconds * rate).rounded())
        let songOffset = (Double(startFrame) * rate / inFormat.sampleRate - Double(blendFrames)) / rate

        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                       AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: out, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        var written = 0

        // 1. The blend, then silence if the file is shorter than the numbers say (keeps the song's place exact).
        if rate == blendRate {
            let blendBuffer = try buffer(blendFile.processingFormat)
            while written < blendFrames {
                let want = AVAudioFrameCount(min(Int(chunk), blendFrames - written))
                blendBuffer.frameLength = 0
                if blendFile.framePosition < blendFile.length {
                    try blendFile.read(into: blendBuffer, frameCount: want)
                }
                if blendBuffer.frameLength == 0 { break }
                try file.write(from: try stereo(blendBuffer, as: outFormat))
                written += Int(blendBuffer.frameLength)
            }
        } else {
            let sound = try convertedBlend(blendFile, frames: wantedBlend, song: song, from: startFrame, to: rate)
            let count = min(sound.left.count, sound.right.count, blendFrames)
            while written < count {
                let piece = try buffer(outFormat)
                let n = min(Int(chunk), count - written)
                piece.frameLength = AVAudioFrameCount(n)
                guard let data = piece.floatChannelData else { throw Failure.noBuffer }
                for i in 0..<n {
                    data[0][i] = sound.left[written + i]
                    data[1][i] = sound.right[written + i]
                }
                try file.write(from: piece)
                written += n
            }
        }
        while written < blendFrames {
            let pad = try buffer(outFormat)
            pad.frameLength = AVAudioFrameCount(min(Int(chunk), blendFrames - written))
            zero(pad)
            try file.write(from: pad)
            written += Int(pad.frameLength)
        }

        // 2. The rest of the incoming song from `incomingFrom`.
        song.framePosition = startFrame
        var remaining = song.length - startFrame
        let inBuffer = try buffer(inFormat)

        if keepsSong {
            while remaining > 0 {
                guard try readSong(song, into: inBuffer, left: remaining) else { break }
                try file.write(from: try stereo(inBuffer, as: outFormat))
                written += Int(inBuffer.frameLength)
                remaining -= Int64(inBuffer.frameLength)
            }
            return Result(url: out, frames: written, blendFrames: blendFrames, rate: rate, songOffset: songOffset)
        }

        // A very high rate (or more than two channels): convert in chunks. The input callback never reads at or past the
        // end of the file (that is what failed with OSStatus -39 in the first try).
        guard let converter = AVAudioConverter(from: inFormat, to: outFormat) else { throw Failure.noConverter }
        // .normal = no delay: the first frame out belongs to the first frame in. (.none shifts everything by the
        // resampler's own delay, which is heard as a click at the join.)
        converter.primeMethod = .normal
        let ratio = rate / inFormat.sampleRate
        // Start a little before the join and throw the first converted frames away: the resampler needs a run-up,
        // and without one the song would fade in over its first few milliseconds.
        let runUp = min(startFrame, AVAudioFramePosition(inFormat.sampleRate * 0.05))
        song.framePosition = startFrame - runUp
        var toSkip = Int((Double(runUp) * ratio).rounded())
        let outBuffer = try buffer(outFormat, capacity: AVAudioFrameCount(Double(chunk) * ratio) + 512)
        let songLeft = Counter(remaining + runUp)
        var ended = false
        while !ended {
            var failure: NSError?
            let status = converter.convert(to: outBuffer, error: &failure) { _, inStatus in
                if songLeft.value <= 0 {
                    inStatus.pointee = .endOfStream
                    return nil
                }
                var got = false
                do { got = try readSong(song, into: inBuffer, left: songLeft.value) } catch { songLeft.failure = error }
                if !got {
                    songLeft.value = 0
                    inStatus.pointee = .endOfStream
                    return nil
                }
                songLeft.value -= Int64(inBuffer.frameLength)
                inStatus.pointee = .haveData
                return inBuffer
            }
            if let stopped = songLeft.failure { throw stopped }
            if status == .error { throw failure ?? Failure.noConverter }
            if toSkip > 0, outBuffer.frameLength > 0 {
                let drop = min(toSkip, Int(outBuffer.frameLength))
                let keep = Int(outBuffer.frameLength) - drop
                if let data = outBuffer.floatChannelData {
                    for c in 0..<Int(outBuffer.format.channelCount) {
                        for i in 0..<keep { data[c][i] = data[c][i + drop] }
                    }
                }
                outBuffer.frameLength = AVAudioFrameCount(keep)
                toSkip -= drop
            }
            if outBuffer.frameLength > 0 {
                try file.write(from: outBuffer)
                written += Int(outBuffer.frameLength)
            }
            if status == .endOfStream { ended = true }
        }
        return Result(url: out, frames: written, blendFrames: blendFrames, rate: rate, songOffset: songOffset)
    }

    // The whole blend at the song's rate. A converter lets go of the sound over its last few frames, right where the
    // song takes over, so a moment of the song itself is put behind the blend first and cut off again by the caller.
    private static func convertedBlend(_ blend: AVAudioFile, frames: Int, song: AVAudioFile, from start: AVAudioFramePosition,
                                       to rate: Double) throws -> (left: [Float], right: [Float]) {
        let blendRate = blend.processingFormat.sampleRate
        var sound = try GaplessJoinMaker.read(blend, from: 0, count: min(frames, Int(blend.length)))
        for c in 0..<sound.count where sound[c].count < frames {
            sound[c] += [Float](repeating: 0, count: frames - sound[c].count)
        }
        let after = try GaplessJoinMaker.read(song, from: Int(start), count: Int(rate * 0.1))
        let (moreLeft, moreRight) = try GaplessJoinMaker.resample(left: after[0], right: after.count > 1 ? after[1] : after[0],
                                                                  from: rate, to: blendRate)
        let left = sound[0] + moreLeft
        let right = (sound.count > 1 ? sound[1] : sound[0]) + moreRight
        return try GaplessJoinMaker.resample(left: left, right: right, from: blendRate, to: rate)
    }

    // Reads the next piece of the song. False at its end. A file's stated length can be a little too long, so
    // failing in the last second counts as the end; failing earlier throws (the song must not be cut short).
    private static func readSong(_ song: AVAudioFile, into buffer: AVAudioPCMBuffer, left: Int64) throws -> Bool {
        buffer.frameLength = 0
        let nearEnd = Double(left) <= song.processingFormat.sampleRate
        do {
            try song.read(into: buffer, frameCount: AVAudioFrameCount(min(Int64(chunk), left)))
        } catch {
            if nearEnd { return false }
            throw error
        }
        if buffer.frameLength == 0 && !nearEnd { throw Failure.songCutShort }
        return buffer.frameLength > 0
    }

    private static func buffer(_ format: AVAudioFormat, capacity: AVAudioFrameCount = FlatBlendFile.chunk) throws -> AVAudioPCMBuffer {
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw Failure.noBuffer }
        return b
    }

    private static func zero(_ b: AVAudioPCMBuffer) {
        guard let data = b.floatChannelData else { return }
        for c in 0..<Int(b.format.channelCount) {
            for i in 0..<Int(b.frameLength) { data[c][i] = 0 }
        }
    }

    // The blend file is stereo float already; a mono one is copied to both sides.
    private static func stereo(_ b: AVAudioPCMBuffer, as format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if b.format.channelCount == 2 { return b }
        let out = try buffer(format, capacity: b.frameLength)
        out.frameLength = b.frameLength
        guard let src = b.floatChannelData, let dst = out.floatChannelData else { throw Failure.noBuffer }
        for i in 0..<Int(b.frameLength) { dst[0][i] = src[0][i]; dst[1][i] = src[0][i] }
        return out
    }
}
