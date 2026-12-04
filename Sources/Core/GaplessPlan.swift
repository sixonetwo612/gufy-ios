import Foundation

// The plain numbers behind a gapless song change (no AVFoundation here).
// The phone makes a short "join": the last second of the outgoing song up to its last sound,
// then the incoming song from its first sound. It is played with the AutoMix hand-over.
enum GaplessPlan {
    // How much of the outgoing song's end goes into the join.
    static let tailSeconds = 1.0
    // Only this much at each edge of a song is searched for silence. Silence that fills the whole
    // searched stretch is left alone (the song is treated as having no edge silence).
    static let scanSeconds = 30.0
    // Kept before the first sound and after the last one, so a soft attack or a fading tail is not clipped.
    static let leadMargin = 0.020
    static let trailMargin = 0.100

    // Where the incoming song starts, as a frame in that song. `head` is its first samples (mono), from frame 0.
    // trim false -> 0. All quiet -> 0. Else max(0, firstSound - round(leadMargin * rate)).
    // Example at 44100 Hz: 1.0 s of zeros then a tone, trim true -> 44100 - 882 = 43218. Sound at frame 100 -> 0.
    static func startFrame(head: [Float], rate: Double, trim: Bool) -> Int {
        guard trim else { return 0 }
        // Look only at the first scanSeconds.
        let limit = Int((scanSeconds * rate).rounded())
        let part = head.count > limit ? Array(head[0..<limit]) : head
        guard let first = SilenceFinder.firstSound(part, rate: rate) else { return 0 }
        return max(0, first - Int((leadMargin * rate).rounded()))
    }

    // Where the outgoing song ends, as a frame in that song. `tail` is its last samples (mono); `tailStart` is the
    // song frame of tail[0]; `total` is the song's length in frames.
    // trim false -> total. All quiet -> total. Else min(total, tailStart + lastSound + round(trailMargin * rate)).
    // Example at 44100 Hz: the whole 4.5 s song (1.0 s zeros + 2.0 s tone + 1.5 s zeros), tailStart 0,
    // total 198450, trim true -> 132300 + 4410 = 136710.
    static func endFrame(tail: [Float], tailStart: Int, total: Int, rate: Double, trim: Bool) -> Int {
        guard trim else { return total }
        // Look only at the last scanSeconds.
        let limit = Int((scanSeconds * rate).rounded())
        var part = tail
        var start = tailStart
        if tail.count > limit {
            let drop = tail.count - limit
            part = Array(tail[drop...])
            start += drop
        }
        guard let last = SilenceFinder.lastSound(part, rate: rate) else { return total }
        return min(total, start + last + Int((trailMargin * rate).rounded()))
    }

    // The cut numbers for the hand-over. The join file is `tailSeconds` long at the incoming song's rate.
    // outgoingEnd = endA / rateA - tailSeconds (never below 0), fromFrame 0, toFrame = round(tailSeconds * rateB),
    // incomingFrom = startB / rateB, rate = Int(rateB).
    // Example: splice(endA: 441000, rateA: 44100, startB: 0, rateB: 44100) -> outgoingEnd 9.0, toFrame 44100,
    // incomingFrom 0, blendSeconds 1.0, incomingOffset -1.0.
    static func splice(endA: Int, rateA: Double, startB: Int, rateB: Double) -> BlendSplice {
        let end = max(0, Double(endA) / rateA - tailSeconds)
        return BlendSplice(outgoingEnd: end,
                           fromFrame: 0,
                           toFrame: Int((tailSeconds * rateB).rounded()),
                           incomingFrom: Double(startB) / rateB,
                           rate: Int(rateB))
    }
}

// When a gapless join is made, and when the plain change is kept.
enum GaplessRules {
    // The join is made this long before the outgoing song ends.
    static let makeLeadSeconds = 20.0
    // The join plus the rest of the incoming song is written as one file; bigger than this is not made.
    static let maxFlatBytes: Int64 = 400_000_000
    // The phone must have this much free space for a join to be written.
    static let minFreeBytes: Int64 = 1_000_000_000
    // Less than this before the end there is no time left to make and line up a join.
    static let minSecondsLeft = 6.0
    // Songs shorter than this keep the plain change.
    static let minSongSeconds = 5.0

    // Settings keys (both default to on when nothing is stored).
    static let gaplessKey = "playback.gapless"
    static let skipSilenceKey = "playback.skipSilence"

    // nil = make the join. Else the reason for the log, checked in this order:
    //   repeatOne                                   -> "repeat one"
    //   currentHow == "streaming mp3"               -> "streaming"
    //   !nextOnDisk                                 -> "file not on disk"
    //   outSeconds or inSeconds < minSongSeconds    -> "short"
    //   inSeconds * inRate * 8 > maxFlatBytes       -> "too long"   (the flat file is 8 bytes a frame)
    //   freeBytes < minFreeBytes                    -> "disk low"
    //   secondsLeft < minSecondsLeft                -> "late"
    // `currentHow` is "file", "streaming" or "streaming mp3" (how the outgoing song is being played).
    // Example: ("file", true, 200, 240, 44100, false, 5_000_000_000, 20) -> nil.
    // Example: inSeconds 1200 at 48000 Hz (460.8 MB) -> "too long".
    static func fallbackReason(currentHow: String, nextOnDisk: Bool, outSeconds: Double, inSeconds: Double,
                               inRate: Double, repeatOne: Bool, freeBytes: Int64, secondsLeft: Double) -> String? {
        if repeatOne { return "repeat one" }
        if currentHow == "streaming mp3" { return "streaming" }
        if !nextOnDisk { return "file not on disk" }
        if outSeconds < minSongSeconds || inSeconds < minSongSeconds { return "short" }
        if inSeconds * inRate * 8 > Double(maxFlatBytes) { return "too long" }
        if freeBytes < minFreeBytes { return "disk low" }
        if secondsLeft < minSecondsLeft { return "late" }
        return nil
    }

    // Whether silence is cut at this change: only with the switch on, and never between album neighbours.
    static func trims(skipSilence: Bool, albumNeighbours: Bool) -> Bool {
        return skipSilence && !albumNeighbours
    }

    // Album neighbours: both songs are on the same album and the incoming one is the very next track
    // (same disc, track + 1). An unknown disc counts as disc 1. An unknown or empty album, or an
    // unknown track number -> false.
    // Example: ("A", 1, 3, "A", 1, 4) -> true; ("A", 1, 3, "A", 1, 5) -> false; ("A", 1, 3, "B", 1, 4) -> false;
    // (nil, 1, 3, nil, 1, 4) -> false; ("A", nil, 3, "A", nil, 4) -> true; ("A", 1, 9, "A", 2, 1) -> false;
    // ("", 1, 3, "", 1, 4) -> false.
    static func albumNeighbours(outAlbum: String?, outDisc: Int?, outTrack: Int?,
                                inAlbum: String?, inDisc: Int?, inTrack: Int?) -> Bool {
        guard let outAlbum = outAlbum, let inAlbum = inAlbum,
              !outAlbum.isEmpty, outAlbum == inAlbum,
              let outTrack = outTrack, let inTrack = inTrack else { return false }
        return (outDisc ?? 1) == (inDisc ?? 1) && inTrack == outTrack + 1
    }
}
