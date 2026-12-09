import Foundation

// Batch 9b (B1): finds library tracks for the songs a playlist file asks for. Pure.
// Desktop: secret_player/src/playlist_import.rs LibraryIndex::match_songs. Pinned in Tests/ImportMatchTests.swift.
// Also used by HistoryImport (B2) through `titleKeys` and `artistMatches`.
enum ImportMatch {
    /// A requested length more than this far from the track's length never matches.
    static let maxLengthGap = 25.0
    /// Codecs that earn the lossless bonus (Track.codec, lowercased).
    static let losslessCodecs: Set<String> = ["flac", "alac", "wav", "aiff", "pcm"]

    /// The compare key of a title: first line only; text in [..] and (..) dropped; a trailing " V2",
    /// " Version 3", " ver. 2" (any case, any number) dropped; case and accents folded; letters and digits only.
    /// "Slamm [V2]" -> "slamm", "Café (Live)" -> "cafe", "Up 2 Me" -> "up2me".
    static func titleKey(_ title: String) -> String {
        return "" // TODO(B1)
    }

    /// The keys a requested title may match: titleKey of the whole title, plus titleKey of the part before the
    /// first " - " when there is one and its key is not empty ("Slamm - 2023 Remaster" -> ["slamm2023remaster",
    /// "slamm"]). No repeats, whole title first.
    static func titleKeys(_ title: String) -> [String] {
        return [] // TODO(B1)
    }

    /// True when `artist` is empty, or a name in ImportText.names(artist) equals (case and accent folded) a name
    /// in ImportText.names of the track's trackArtist or of its artist.
    static func artistMatches(_ track: Track, artist: String) -> Bool {
        return false // TODO(B1)
    }

    /// Built once per import (20,000 tracks: tracks are grouped by titleKey up front, never scanned per song).
    struct Index {
        init(tracks: [Track]) {
            // TODO(B1)
        }

        /// One answer per wanted song, in order (nil = not found). Rules, in order:
        ///  1. A song with a `path`: a track whose `file` (or `part`), with "\" read as "/" and lowercased, ends
        ///     with the path's last two components ("folder/file.ext", "\" read as "/", lowercased) wins.
        ///  2. Else candidates: tracks whose titleKey is one of titleKeys(song.title) and artistMatches(song.artist).
        ///  3. Score = 100 - |song.seconds - track length| (both known; over maxLengthGap = not a candidate),
        ///     +5 same album (titleKey of album names equal, song album not empty), +2 lossless codec.
        ///     Highest score wins; a tie keeps the track that came first in `tracks`.
        func match(_ songs: [WantedSong]) -> [Track?] {
            return songs.map { _ in nil } // TODO(B1)
        }
    }
}
