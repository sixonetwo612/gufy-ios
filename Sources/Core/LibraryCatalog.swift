import CryptoKit
import Foundation

// The library list the phone sends to the Gufy server (PUT /api/library/songs), so the server can search it for a party's guests and
// find lyrics for every song. Pure. Sent again only when `fingerprint` changes (LibraryUploader, App).
enum LibraryCatalog {
    // The server's limits (src/library.rs): longer text is cut here so the song is not skipped there.
    static let maxKey = 64
    static let maxText = 200
    static let maxFile = 1024
    static let maxSongs = 60_000

    // One entry per track with a key and a title (others are left out), in the library's order, fields cut to the limits, the
    // trackArtist when the track has one else the album artist, durationMs kept only when 0...6 h. At most maxSongs.
    static func entries(from tracks: [Track]) -> [LibrarySongWire] {
        var out: [LibrarySongWire] = []
        out.reserveCapacity(min(tracks.count, maxSongs))
        for track in tracks where out.count < maxSongs {
            let key = track.key
            let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, key.count <= maxKey, !title.isEmpty else { continue }
            let artist = track.trackArtist.isEmpty ? track.artist : track.trackArtist
            let duration = track.durationMs.flatMap { (0...21_600_000).contains($0) ? $0 : nil }
            out.append(LibrarySongWire(key: key, file: String((track.file ?? "").prefix(maxFile)),
                                       title: String(title.prefix(maxText)), artist: String(artist.prefix(maxText)),
                                       album: String(track.album.prefix(maxText)), durationMs: duration))
        }
        return out
    }

    // A short hex digest of the list that does not depend on its order: SHA-256 over the entries sorted by key, each written as
    // key, file, title, artist, album, duration (empty when nil) joined by tabs, one per line. Same songs -> same fingerprint.
    static func fingerprint(_ entries: [LibrarySongWire]) -> String {
        var hasher = SHA256()
        for entry in entries.sorted(by: { $0.key < $1.key }) {
            let line = [entry.key, entry.file, entry.title, entry.artist, entry.album, entry.durationMs.map(String.init) ?? ""]
                .joined(separator: "\t") + "\n"
            hasher.update(data: Data(line.utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
