import Foundation

// Phase 12 batch 9b: playlist and listening-history import. Pure types, no I/O.
// Desktop behaviour copied from secret_player's playlist_import.rs and history_import.rs.

/// One song a playlist file asks for.
struct WantedSong: Equatable {
    var title: String
    var artist: String = ""      // "" when the list names none
    var album: String = ""       // "" when unknown
    var seconds: Double? = nil   // its length, when the file gives it
    var path: String = ""        // an M3U file line, else ""
}

/// One playlist read from a file. A CSV with a "playlist name" column can hold several.
struct ImportedList: Equatable {
    var name: String
    var songs: [WantedSong]
}

enum PlaylistImportError: Error, Equatable {
    case empty            // no song could be read
    case youTubeIdsOnly   // a YouTube Takeout playlist file: only video ids, no titles to match
}

/// One play read from a history export, before matching.
struct ImportedPlay: Equatable {
    var start: Date       // when the play started
    var title: String
    var artist: String
    var album: String = ""
    var ms: Int? = nil    // how long it was played, when the file says
}

/// What one history file gave.
struct HistoryParsed: Equatable {
    var plays: [ImportedPlay] = []   // long enough to count (>= HistoryImport.shortestMs, or length unknown)
    var short = 0                    // left out: played less than 30 s
    var skipped = 0                  // rows that were not songs: podcasts, no title, a date that would not read

    mutating func add(_ other: HistoryParsed) {
        plays += other.plays
        short += other.short
        skipped += other.skipped
    }
}

/// Matching and dedupe done, shown to the user before anything is saved.
struct HistoryImportSummary: Equatable {
    var records: [PlayRecord] = []   // new plays to add, every one `imported == true`, oldest first
    var notInLibrary = 0             // plays whose song is not in the library (not stored)
    var alreadyHere = 0              // plays the history already has (or that appear twice in the files)
}

/// Pages for `-OpenPage import:playlist` / `import:history` and the Settings links.
enum ImportRoute: Hashable {
    case playlist
    case history
}
