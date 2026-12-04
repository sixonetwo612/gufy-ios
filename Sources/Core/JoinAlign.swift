import Foundation

// Lines up a blend's joins with the way THIS phone decodes a song.
//
// The server cuts the blend from ffmpeg's decode of each song. Apple's decoders place some files a little
// differently (a headerless MP3 sounds 12 ms earlier, for one), which is heard as a click or a repeated
// sliver of sound where the old song hands over to the blend and the blend hands over to the new song.
// Each edge of the blend still holds plain song audio, so we find where that same audio sits in the phone's
// own decode and move the join by the difference. If the match is not clear, nothing moves.

// The plain song audio at both edges of a blend (one channel, at the blend's rate).
struct BlendEdges: Equatable {
    var rate: Int
    var outWindow: [Float]    // the render's first frames: the outgoing song from `outStart` on
    var outStart: Double      // seconds into the outgoing song where outWindow begins (server timing)
    var inWindow: [Float]     // the render just before its join zone: the incoming song
    var inEnd: Double         // seconds into the incoming song where inWindow ends (server timing)

    // Cuts the two windows out of the render. `pcm` is the raw render (interleaved stereo float32, 8 bytes a frame).
    // Nil when the render is too short to hold them.
    static func make(pcm: Data, rate: Int, entry: AutoMixEntry, splice: BlendSplice) -> BlendEdges? {
        let frames = pcm.count / 8
        let size = splice.fromFrame                         // the preroll's length (0.25 s)
        let inStart = frames - entry.joinFrames - size
        guard rate > 0, size > 0, inStart >= splice.fromFrame else { return nil }
        func mono(_ from: Int, _ count: Int) -> [Float] {
            return pcm.withUnsafeBytes { raw -> [Float] in
                var out = [Float](repeating: 0, count: count)
                for i in 0..<count {
                    let l = raw.loadUnaligned(fromByteOffset: (from + i) * 8, as: Float.self)
                    let r = raw.loadUnaligned(fromByteOffset: (from + i) * 8 + 4, as: Float.self)
                    out[i] = (l + r) * 0.5
                }
                return out
            }
        }
        return BlendEdges(rate: rate, outWindow: mono(0, size), outStart: entry.outStart,
                          inWindow: mono(inStart, size), inEnd: Double(entry.resumeFrame) / Double(rate))
    }
}

enum JoinAlign {
    struct Match: Equatable {
        let lag: Int          // the window's sound sits `lag` frames LATER in the song than expected (negative = earlier)
        let score: Double     // 0...1, how well they agree (1 = identical)
    }

    static let searchSeconds = 0.15      // how far from the expected place we look, each way
    static let minScore = 0.85           // below this the agreement is not clear
    static let minMargin = 0.15          // the best place must beat any other place by this much
    static let step = 8                  // the coarse search looks at every 8th frame

    // Where does `window` sit in `song`? `song[before + i]` is the frame the window's frame i is expected to
    // match, `before` and `after` are how many extra frames the song holds each side. Returns nil unless one
    // place agrees clearly better than all others (silence, noise and repeating sound give nil).
    static func match(window: [Float], song: [Float], before: Int, after: Int) -> Match? {
        let n = window.count
        guard n >= 64 * step, before >= 0, after >= 0, song.count >= before + n + after else { print("JOINDBG bad sizes n=\(n) before=\(before) after=\(after) song=\(song.count)"); return nil }
        // Quiet audio has nothing to compare.
        var windowEnergy = 0.0
        for v in window { windowEnergy += Double(v) * Double(v) }
        guard (windowEnergy / Double(n)).squareRoot() > 1e-4 else { return nil }

        // Coarse: sums of 8 frames, every 8th lag. `sums[i]` = song[i ..< i+8] added up.
        let blocks = n / step
        var wd = [Double](repeating: 0, count: blocks)
        for k in 0..<blocks {
            var s = 0.0
            for j in 0..<step { s += Double(window[k * step + j]) }
            wd[k] = s
        }
        var wdEnergy = 0.0
        for v in wd { wdEnergy += v * v }
        guard wdEnergy > 0 else { return nil }
        var prefix = [Double](repeating: 0, count: song.count + 1)
        for i in 0..<song.count { prefix[i + 1] = prefix[i] + Double(song[i]) }

        var lags: [Int] = []
        var scores: [Double] = []
        var lag = -before
        while lag <= after {
            let o = before + lag
            var dot = 0.0, energy = 0.0
            for k in 0..<blocks {
                let a = o + k * step
                let s = prefix[a + step] - prefix[a]
                dot += wd[k] * s
                energy += s * s
            }
            lags.append(lag)
            scores.append(energy > 0 ? dot / (wdEnergy * energy).squareRoot() : 0)
            lag += step
        }
        guard let bestIndex = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
        // The runner-up must be well away from the winner (the winner's own slope does not count).
        var second = -1.0
        for i in scores.indices where abs(lags[i] - lags[bestIndex]) > 3 * step { second = max(second, scores[i]) }

        // Fine: every frame near the coarse winner.
        var bestLag = lags[bestIndex]
        var bestScore = -1.0
        for l in (lags[bestIndex] - step)...(lags[bestIndex] + step) where l >= -before && l <= after {
            let o = before + l
            var dot = 0.0, energy = 0.0
            for i in 0..<n {
                let s = Double(song[o + i])
                dot += Double(window[i]) * s
                energy += s * s
            }
            let score = energy > 0 ? dot / (windowEnergy * energy).squareRoot() : 0
            if score > bestScore { bestScore = score; bestLag = l }
        }
        print("JOINDBG n=\(n) before=\(before) after=\(after) coarse=\(lags[bestIndex]) score=\(scores[bestIndex]) second=\(second) fine=\(bestLag) fineScore=\(bestScore)")
        guard bestScore >= minScore, bestScore - second >= minMargin else { return nil }
        return Match(lag: bestLag, score: bestScore)
    }
}

extension BlendSplice {
    // The same cuts moved by what was measured (seconds). The old song ends `outSeconds` later, the new song is
    // entered `inSeconds` later in the phone's own timing. Nothing else changes.
    func aligned(outSeconds: Double, inSeconds: Double) -> BlendSplice {
        var moved = self
        moved.outgoingEnd = max(0, outgoingEnd + outSeconds)
        moved.incomingFrom = max(0, incomingFrom + inSeconds)
        return moved
    }
}
