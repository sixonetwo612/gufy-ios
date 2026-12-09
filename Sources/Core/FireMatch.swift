import Foundation

// Batch 9a (L3): the fire badge. The Gufy server names its ten most played songs of the last 30 days
// (GET /api/stats/hot?days=30, a JSON array of {rank, title, artist, plays, listeners}); those songs wear a small
// flame wherever they are listed (desktop: secret_player/src/fire.rs). Pinned by Tests/FireMatchTests.swift.

// One song of the server's hot list.
struct HotSong: Codable, Hashable {
    var rank: Int
    var title: String
    var artist: String
    var plays: Int
    var listeners: Int
}

enum FireMatch {
    // The list is read again after this many seconds.
    static let freshSeconds: Double = 600

    // The first line of a text, trimmed, lowercased. "  Woah \nalt" -> "woah"; "" -> "".
    static func firstLine(_ text: String) -> String {
        // TODO(L3)
        return ""
    }

    // Which library songs are hot: track key -> its hot song, the FIRST in list order for which
    // firstLine(hot.title) == firstLine(track.title) and firstLine(hot.artist) is not empty and is equal to, or
    // contained in, firstLine(track.trackArtist) or firstLine(track.artist). Built once each time the list or the
    // library changes, so a row only looks itself up.
    static func matches(_ hot: [HotSong], library: [Track]) -> [String: HotSong] {
        // TODO(L3)
        return [:]
    }

    // Whether to read the list again: not while a read is running; yes when never read, when freshSeconds have passed
    // since the last read, or when the clock went back (now < fetchedAt).
    // (nil, 0, false) -> true; (100, 699, false) -> false; (100, 700, false) -> true; (100, 50, false) -> true;
    // (nil, 0, true) -> false.
    static func isDue(fetchedAt: Double?, now: Double, loading: Bool) -> Bool {
        // TODO(L3)
        return false
    }
}
