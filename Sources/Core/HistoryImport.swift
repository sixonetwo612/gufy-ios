import Foundation

// Batch 9b (B2): reads listening history exported from Spotify, Last.fm and ListenBrainz, matches it to the
// library and drops plays the history already has. Pure, no I/O (the caller reads files; HistoryStore saves).
// Desktop: secret_player/src/history_import.rs. Pinned in Tests/HistoryImportTests.swift.
enum HistoryImport {
    static let extensions = ["json", "jsonl", "csv"]
    /// Plays shorter than this are left out (counted in `short`).
    static let shortestMs = 30_000
    /// A play with no length is taken as this long.
    static let assumedMs = 180_000
    /// Stored seconds are clamped to 1...this.
    static let longestSeconds = 21_600
    /// An imported play this close (either side) to a play of the same track already in the history is the same play.
    static let samePlaySeconds = 120

    /// Reads one export file. Format by content:
    ///  - JSON array (or {"payload":{"listens":[..]}} / {"listens":[..]}), or JSON lines (one object per line):
    ///    * Spotify extended ("ts" + "ms_played"): ts = when the play ENDED (ImportTime.parse);
    ///      start = ts - ms_played; title "master_metadata_track_name", artist
    ///      "master_metadata_album_artist_name", album "master_metadata_album_album_name". No track name
    ///      (podcast episode) = skipped.
    ///    * Spotify yearly ("endTime" + "msPlayed"): "trackName", "artistName", no album; start = endTime - ms.
    ///    * ListenBrainz ("listened_at", seconds since 1970 = start): "track_metadata" {"track_name",
    ///      "artist_name", "release_name", "additional_info" {"duration_ms" or "duration" in seconds}}.
    ///  - Else CSV (Last.fm export; comma, or ";" when the first line has more ";" than ","): with headings
    ///    (an artist column "artist"/"artist name"/"artist_name", title "track"/"title"/"track name"/"track_name"/
    ///    "name", album "album"/"album name"/"album_name", time "date"/"time"/"timestamp"/"uts"/"utc_time"/
    ///    "date_text"), or headerless rows "artist,album,track,date". Time = start; no length.
    /// A play with ms < shortestMs counts in `short`; a row with no title or a time that will not read counts in
    /// `skipped`. A file that is none of these gives an empty result.
    static func parse(data: Data, fileName: String) -> HistoryParsed {
        return HistoryParsed() // TODO(B2)
    }

    /// Matches and dedupes. Rules that must always hold:
    ///  - Track: titleKey(title) equal (ImportMatch.titleKey of the play's title, or of its part before " - ")
    ///    and ImportMatch.artistMatches; several: the first in `tracks`. None: counts in notInLibrary.
    ///  - Record: time = Int(start), track = key, album = albumKey, artist = track.artist,
    ///    seconds = (ms ?? assumedMs) / 1000 rounded, clamped 1...longestSeconds, imported = true.
    ///  - Already here: a record of the same track in `existing` (own or imported) whose time is within
    ///    samePlaySeconds; also a second play of the same track at the same time in this import. Counted in
    ///    alreadyHere, not returned.
    ///  - Output sorted by time (stable). Fast for 200,000 plays x 20,000 tracks x 100,000 existing: index
    ///    tracks by titleKey and existing times by track (sorted, binary search), never a nested scan.
    static func prepare(plays: [ImportedPlay], tracks: [Track], existing: [PlayRecord]) -> HistoryImportSummary {
        return HistoryImportSummary(notInLibrary: plays.count) // TODO(B2)
    }
}

// Batch 9b (B2): the date forms history exports use. All UTC.
enum ImportTime {
    /// Reads: whole seconds since 1970 ("1612096496"; a number over 100,000,000,000 is milliseconds);
    /// "2021-01-31T12:34:56Z" (also with fractional seconds or "+00:00"); "2021-01-31 12:34" and
    /// "2021-01-31 12:34:56"; "31 Jan 2021 12:34"; "31 Jan 2021, 12:34". Years outside 1970...2200: nil.
    static func parse(_ text: String) -> Date? {
        return nil // TODO(B2)
    }
}
