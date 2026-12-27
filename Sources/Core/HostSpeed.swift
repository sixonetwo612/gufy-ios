import Foundation

// Listen along: the server says where the host is, not how fast. The speed is worked out from two reports of the
// same song: how far the song moved against how much server time passed. Pure: callers pass the times in.
struct HostSpeed {
    /// The host's speed as far as we know: 1 until two estimates in a row agree on another.
    private(set) var speed = 1.0

    private struct Report {
        let song: String
        let positionMs: Int
        let atMs: Int64        // server time of the host's report
        let playing: Bool
    }
    private var last: Report?
    private var pending: Double?       // the choice the last estimate named

    mutating func saw(song: String, positionMs: Int, atMs: Int64, playing: Bool) {
        if let last, atMs == last.atMs { return }      // the same report again
        let before = last
        last = Report(song: song, positionMs: positionMs, atMs: atMs, playing: playing)
        // Only two playing reports of one song, 5 to 40 s apart, say something (atMs going backwards: start over).
        guard let before, before.song == song, before.playing, playing,
              (5_000...40_000).contains(atMs - before.atMs) else { pending = nil; return }
        let ratio = Double(positionMs - before.positionMs) / Double(atMs - before.atMs)
        // A ratio near none of the speeds (the host jumped) is no estimate.
        guard let choice = PlaybackSpeed.choices.first(where: { abs($0 - ratio) <= 0.02 + 1e-9 }) else { pending = nil; return }
        if pending == choice { speed = choice }
        pending = choice
    }

    /// Leaving or joining a room, or a new host.
    mutating func reset() { self = HostSpeed() }
}
