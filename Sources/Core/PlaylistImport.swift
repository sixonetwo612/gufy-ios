import Foundation

// Batch 9b (B1): reads a playlist from a file or pasted text. Pure, no I/O (the caller reads the file).
// Desktop: secret_player/src/playlist_import.rs (CSV/TSV, M3U, plain lines). New here: Spotify JSON,
// Apple Music XML, YouTube detection. Pinned in Tests/PlaylistImportTests.swift.
enum PlaylistImport {
    /// File extensions the picker offers.
    static let extensions = ["csv", "tsv", "txt", "m3u", "m3u8", "json", "xml"]

    /// Reads one file. Text: UTF-8, UTF-8 with BOM, UTF-16 LE/BE with BOM (Apple Music's .txt export is UTF-16).
    /// Format, first match wins:
    ///  1. JSON with "playlists": Spotify account data (Playlist1.json):
    ///     {"playlists":[{"name":..,"items":[{"track":{"trackName","artistName","albumName"}}]}]}; items without
    ///     a "track" (episodes) are skipped. One list per playlist.
    ///  2. XML plist (Apple Music / iTunes "Export Playlist" or Library.xml): "Tracks" dict of {Name, Artist,
    ///     Album, Total Time (ms)}; "Playlists" array of {Name, Playlist Items:[{Track ID}]}, in that order. Lists
    ///     with the plist keys "Master" or "Distinguished Kind" are skipped. No playlists: one list of all tracks.
    ///  3. M3U: extension m3u/m3u8 or text starting "#EXTM3U". "#EXTINF:<secs>,<Artist - Title>" gives the
    ///     length and the name (ImportText.splitLine); the next non-# non-blank line is `path`. A path without EXTINF:
    ///     the title is the file name without folder and extension. List name = file name without extension.
    ///  4. Table: the first line has a title heading and an artist heading (lowercased, trimmed, quotes off).
    ///     Tab-separated when the first line has a tab, else comma (CSVTable rules for quotes).
    ///     Title headings: "track name", "title", "song", "song name", "name", "track", "song title".
    ///     Artist: "artist name(s)", "artist name", "artist", "artists", "artist(s)", "artist name 1".
    ///     Album: "album name", "album", "album title". Length (ImportText.seconds; ms when the heading has
    ///     "ms"): "track duration (ms)", "duration (ms)", "duration_ms", "duration", "length", "time".
    ///     Playlist: "playlist name", "playlist": one list per distinct name in first-seen order, else one list
    ///     named after the file. Rows without a title are skipped.
    ///     A table with a "video id" heading and no title heading is a YouTube Takeout playlist: throw .youTubeIdsOnly.
    ///  5. Anything else: plain lines (parse(text:name:)).
    /// Throws .empty when no song was read.
    static func parse(data: Data, fileName: String) throws -> [ImportedList] {
        throw PlaylistImportError.empty // TODO(B1)
    }

    /// Pasted text: one song per line through ImportText.splitLine. A text that looks like a table (rule 4) or
    /// M3U (rule 3) is read as one. Returns one list named `name`, or [] when no song was read.
    static func parse(text: String, name: String) -> [ImportedList] {
        return [] // TODO(B1)
    }

    /// The text of a file, by its BOM (UTF-8 / UTF-16 LE / UTF-16 BE), else UTF-8, else Latin-1. BOM removed.
    static func decodeText(_ data: Data) -> String {
        return "" // TODO(B1)
    }
}
