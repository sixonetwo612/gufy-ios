import Foundation
import Accelerate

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
    nonisolated(unsafe) static var minScore = 0.85           // below this the agreement is not clear (a var only so a test of lossy noise can relax it)
    static let minMargin = 0.15          // the best place must beat any other place by this much
    static let step = 8                  // the coarse search looks at every 8th frame
    static let picks = 8                 // how many separate places get a full-precision look
    static let farFrames = 24            // places closer than this to the winner are its own slope, not a rival

    // Is the winner clear enough? Either it beats every rival by a good margin, or it is almost perfect
    // (0.95+) and the rival is far less perfect than it is (so a beat that repeats the same sound with
    // small differences is still told apart from a true copy). A wrong place scores ~0.99 only for a
    // near-identical repeat, which this rule cannot tell apart; that case is accepted rarely.
    static func isClear(top: Double, second: Double) -> Bool {
        guard top >= minScore else { return false }
        if top - second >= minMargin { return true }
        return top >= 0.95 && 1 - second >= 5 * (1 - top) + 0.005
    }

    // Where does `window` sit in `song`? `song[before + i]` is the frame the window's frame i is expected to
    // match, `before` and `after` are how many extra frames the song holds each side. Returns nil unless one
    // place agrees clearly better than all others (silence, noise and repeating sound give nil).
    static func match(window: [Float], song: [Float], before: Int, after: Int) -> Match? {
        let n = window.count
        guard n >= 64 * step, before >= 0, after >= 0, song.count >= before + n + after else { return nil }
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
        // sums[i] = song[i ..< i+8] added up, and its square (so each lag is two fast strided sums).
        var prefix = [Double](repeating: 0, count: song.count + 1)
        for i in 0..<song.count { prefix[i + 1] = prefix[i] + Double(song[i]) }
        let sumCount = song.count + 1 - step
        var sums = [Double](repeating: 0, count: sumCount)
        var squares = [Double](repeating: 0, count: sumCount)
        for i in 0..<sumCount { sums[i] = prefix[i + step] - prefix[i]; squares[i] = sums[i] * sums[i] }

        var lags: [Int] = []
        var scores: [Double] = []
        var lag = -before
        while lag <= after {
            let o = before + lag
            var dot = 0.0, energy = 0.0
            sums.withUnsafeBufferPointer { s in
                squares.withUnsafeBufferPointer { q in
                    wd.withUnsafeBufferPointer { w in
                        vDSP_dotprD(w.baseAddress!, 1, s.baseAddress! + o, vDSP_Stride(step), &dot, vDSP_Length(blocks))
                        vDSP_sveD(q.baseAddress! + o, vDSP_Stride(step), &energy, vDSP_Length(blocks))
                    }
                }
            }
            lags.append(lag)
            scores.append(energy > 0 ? dot / (wdEnergy * energy).squareRoot() : 0)
            lag += step
        }
        // Take the best coarse places one by one (after each pick, the places right next to it are dropped),
        // and look at every frame around each pick. Bass-heavy music has several places that look alike, so the
        // winner is judged against the best of the OTHER places, found at full precision.
        let windowD = window.map { Double($0) }
        let songD = song.map { Double($0) }
        var left = scores
        var refined: [(lag: Int, score: Double)] = []
        for _ in 0..<picks {
            guard let i = left.indices.max(by: { left[$0] < left[$1] }), left[i] >= 0 else { break }
            var bestLag = lags[i]
            var bestScore = -1.0
            for l in (lags[i] - step)...(lags[i] + step) where l >= -before && l <= after {
                let o = before + l
                var dot = 0.0, energy = 0.0
                songD.withUnsafeBufferPointer { s in
                    windowD.withUnsafeBufferPointer { w in
                        vDSP_dotprD(w.baseAddress!, 1, s.baseAddress! + o, 1, &dot, vDSP_Length(n))
                        vDSP_svesqD(s.baseAddress! + o, 1, &energy, vDSP_Length(n))
                    }
                }
                let score = energy > 0 ? dot / (windowEnergy * energy).squareRoot() : 0
                if score > bestScore { bestScore = score; bestLag = l }
            }
            refined.append((bestLag, bestScore))
            for j in left.indices where abs(lags[j] - lags[i]) <= step { left[j] = -1 }
        }
        guard let winner = refined.max(by: { $0.score < $1.score }) else { return nil }
        // The runner-up must be well away from the winner (the winner's own slope does not count).
        var second = -1.0
        for r in refined where abs(r.lag - winner.lag) > farFrames { second = max(second, r.score) }
        guard isClear(top: winner.score, second: second) else { return nil }
        return Match(lag: winner.lag, score: winner.score)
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
