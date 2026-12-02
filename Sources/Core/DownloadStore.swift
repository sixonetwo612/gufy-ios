import Foundation

// The saved list of downloaded albums and playlists, and their song and cover files.
// Folder layout: <folder>/index.json (groups + songs), <folder>/songs/<fnv1a64Hex("trackKey|tag")>.<ext>,
// <folder>/covers/<fnv1a64Hex(thumb)>.jpg. The folder is excluded from iCloud backup.
// Thread safe (one lock); every change rewrites index.json atomically. A song listed in the index whose file is
// missing on disk is dropped when the store loads. Never logs names, keys or paths.
final class DownloadStore: @unchecked Sendable {
    let folder: URL

    // Application Support/Gufy/Downloads (created if missing).
    static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Gufy", isDirectory: true).appendingPathComponent("Downloads", isDirectory: true)
    }

    // Creates the folders, marks them excluded from backup and loads index.json (empty when absent or unreadable).
    init(folder: URL) {
        self.folder = folder
        // TODO(dl-core)
    }

    var songsFolder: URL { folder.appendingPathComponent("songs", isDirectory: true) }
    var coversFolder: URL { folder.appendingPathComponent("covers", isDirectory: true) }

    // Oldest first.
    var groups: [DownloadGroup] { [] }  // TODO(dl-core)
    // By trackKey.
    var songs: [String: DownloadedSong] { [:] }  // TODO(dl-core)

    func group(kind: DownloadKind, key: String) -> DownloadGroup? {
        return nil  // TODO(dl-core)
    }

    // Adds a group, or updates one with the same id (new title/subtitle/thumb/trackKeys, keeps its addedAt and
    // place). Songs no longer listed by any group are deleted.
    func add(_ group: DownloadGroup) {
        // TODO(dl-core)
    }

    // Removes a group and deletes the song files no other group lists. Returns how many song files were deleted.
    // Covers stay (they are small and shared). Unknown group → 0.
    @discardableResult
    func remove(kind: DownloadKind, key: String) -> Int {
        return 0  // TODO(dl-core)
    }

    // Removes every group, song and cover.
    func removeAll() {
        // TODO(dl-core)
    }

    // DownloadPlan.missing over the saved groups and songs.
    func missing() -> [String] {
        return []  // TODO(dl-core)
    }

    // Puts a finished song file into songs/ and records it. Moves `source` (keepSource false: a URLSession temp
    // file) or copies it (keepSource true: a SongCache file or a fake tone). Replaces an earlier file for the same
    // track. Returns false, and leaves `source` alone, when no group lists trackKey or the file cannot be placed.
    @discardableResult
    func store(trackKey: String, variantTag: String, fileExtension: String, from source: URL,
               keepSource: Bool = false) -> Bool {
        return false  // TODO(dl-core)
    }

    // The downloaded file for a track, or nil (also nil when the file has gone from disk).
    func file(forTrack trackKey: String) -> URL? {
        return nil  // TODO(dl-core)
    }

    func progress(of group: DownloadGroup) -> DownloadProgress {
        return DownloadProgress(done: 0, total: 0, bytes: 0)  // TODO(dl-core)
    }

    // Bytes of all song files plus covers.
    var totalBytes: Int64 { 0 }  // TODO(dl-core)

    // A saved cover for a server cover path, or nil.
    func coverFile(thumb: String) -> URL? {
        return nil  // TODO(dl-core)
    }

    // Saves cover image bytes for a server cover path (overwrites).
    func storeCover(thumb: String, data: Data) {
        // TODO(dl-core)
    }
}
