import Foundation
import AVFoundation

// Measures where the phone's own decode of a song puts the sound that sits at a blend's edge, and moves the
// splice by the difference (see JoinAlign). Blocking: call it off the main thread (OffMain.run).
enum JoinMeasure {
    struct Outcome {
        let splice: BlendSplice
        let outFrames: Int?       // measured shift of the old song's join in blend frames, nil = left as it was
        let inFrames: Int?        // the same for the new song's join
    }

    // Reads `seconds` of the song from `start` (server timing) as one channel at `rate`, with `before` extra
    // frames ahead and `after` behind (fewer when the file is too short; the real counts are returned).
    // Uses AVAudioFile, which places every file type the way the player does.
    static func phoneDecode(_ url: URL, start: Double, frames: Int, rate: Int, wantBefore: Int, wantAfter: Int, channel: Int? = nil)
        -> (song: [Float], before: Int, after: Int)? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sr = file.processingFormat.sampleRate
        guard sr > 0, file.length > 0 else { return nil }
        let ratio = sr / Double(rate)
        // The frame of the file that the window's first frame is expected at (can be between two frames).
        let anchor = start * sr
        let before = min(wantBefore, Int((anchor / ratio).rounded(.down)) - 2)
        guard before >= 0 else { return nil }
        let firstFile = Int((anchor - Double(before) * ratio).rounded(.down)) - 1
        let lastNeeded = Int((anchor + Double(frames + wantAfter) * ratio).rounded(.up)) + 2
        let lastFile = min(lastNeeded, Int(file.length))
        guard firstFile >= 0, lastFile > firstFile else { return nil }
        file.framePosition = AVAudioFramePosition(firstFile)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(lastFile - firstFile)) else { return nil }
        do { try file.read(into: buffer, frameCount: AVAudioFrameCount(lastFile - firstFile)) } catch { return nil }
        let got = Int(buffer.frameLength)
        guard got > 8, let data = buffer.floatChannelData else { return nil }
        let channels = Int(buffer.format.channelCount)
        func raw(_ i: Int) -> Double {
            let k = min(max(i, 0), got - 1)
            // Normally both channels averaged, like the blend's own mono window; `channel` picks one (tests).
            if let c = channel, c < channels { return Double(data[c][k]) }
            var s: Float = 0
            for c in 0..<channels { s += data[c][k] }
            return Double(s) / Double(channels)
        }
        // Output frame j sits at file time anchor + (j - before) * ratio.
        var out: [Float] = []
        var j = 0
        var after = 0
        while true {
            let pos = anchor + Double(j - before) * ratio - Double(firstFile)
            let i = Int(pos.rounded(.down))
            if i + 1 >= got { break }
            let f = pos - Double(i)
            out.append(Float(raw(i) * (1 - f) + raw(i + 1) * f))
            if j >= before + frames { after += 1 }
            j += 1
            if after >= wantAfter { break }
        }
        guard out.count >= before + frames else { return nil }
        return (out, before, out.count - before - frames)
    }

    // Measures both edges. An edge with an unclear match keeps the numbers the server gave.
    static func align(splice: BlendSplice, edges: BlendEdges, outgoing: URL, incoming: URL, channel: Int? = nil) -> Outcome {
        let rate = edges.rate
        let reach = Int(JoinAlign.searchSeconds * Double(rate))
        func shift(_ window: [Float], start: Double, file: URL) -> Int? {
            guard let phone = phoneDecode(file, start: start, frames: window.count, rate: rate, wantBefore: reach, wantAfter: reach, channel: channel) else { print("JOINDBG decode nil"); return nil }
            guard let m = JoinAlign.match(window: window, song: phone.song, before: phone.before, after: phone.after) else { return nil }
            return m.lag
        }
        // The old song's window ends where the blend takes over (outgoingEnd); the new song's ends at its join zone.
        let out = shift(edges.outWindow, start: edges.outStart, file: outgoing)
        let inn = shift(edges.inWindow, start: edges.inEnd - Double(edges.inWindow.count) / Double(rate), file: incoming)
        let moved = splice.aligned(outSeconds: Double(out ?? 0) / Double(rate), inSeconds: Double(inn ?? 0) / Double(rate))
        return Outcome(splice: moved, outFrames: out, inFrames: inn)
    }
}
