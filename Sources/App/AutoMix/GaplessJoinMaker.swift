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
    }

    enum Failure: Error { case unreadable, tooShort }

    // Blocking work: call it off the main thread (OffMain.run).
    // Reads the last `GaplessPlan.scanSeconds` of `out` and the first `scanSeconds` of `incoming` (AVAudioFile),
    // finds the edges with GaplessPlan (trim false = nothing cut), and writes the join with BlendWAV.make +
    // BlendFiles.write. The returned blend has `edges` nil (no alignment is needed: the audio is the song's own).
    // Throws when a file cannot be read or the outgoing song is shorter than the tail.
    static func make(out: URL, incoming: URL, trim: Bool) throws -> (blend: MadeBlend, report: Report) {
        // TODO(W2)
        throw Failure.unreadable
    }
}
