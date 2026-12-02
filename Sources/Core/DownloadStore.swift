import Foundation

// The saved list of downloaded albums and playlists, and their song and cover files.
// Folder layout: <folder>/index.json (groups + songs), <folder>/songs/<fnv1a64Hex("trackKey|tag")>.<ext>,
// <folder>/covers/<fnv1a64Hex(thumb)>.jpg. The folder is excluded from iCloud backup.
// Thread safe (one lock); every change rewrites index.json atomically. A song listed in the index whose file is
// missing on disk is dropped when the store loads. Never logs names, keys or paths.
final class DownloadStore: @unchecked Sendable {
    let folder: URL

    // What index.json holds.
    private struct Index: Codable {
        var groups: [DownloadGroup]
        var songs: [DownloadedSong]
    }

    private let lock = NSLock()
    private var groupList: [DownloadGroup] = []
    private var songMap: [String: DownloadedSong] = [:]   // by trackKey

    // Application Support/Gufy/Downloads (created if missing).
    static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Gufy", isDirectory: true).appendingPathComponent("Downloads", isDirectory: true)
    }

    // Creates the folders, marks them excluded from backup and loads index.json (empty when absent or unreadable).
    init(folder: URL) {
        self.folder = folder
        let fm = FileManager.default
        try? fm.createDirectory(at: songsFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: coversFolder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableFolder = folder
        try? mutableFolder.setResourceValues(values)

        // Load the saved list (empty when missing or unreadable).
        var loaded = Index(groups: [], songs: [])
        if let data = try? Data(contentsOf: indexFile),
           let index = try? JSONDecoder().decode(Index.self, from: data) {
            loaded = index
        }
        groupList = loaded.groups
        // Drop songs whose file has gone from disk.
        var changed = false
        for song in loaded.songs {
            if fm.fileExists(atPath: songsFolder.appendingPathComponent(song.fileName).path) {
                songMap[song.trackKey] = song
            } else {
                changed = true
            }
        }
        // Delete files the index does not list (left over from a crash).
        let listedNames = Set(songMap.values.map { $0.fileName })
        let onDisk = (try? fm.contentsOfDirectory(at: songsFolder, includingPropertiesForKeys: nil)) ?? []
        for file in onDisk where !listedNames.contains(file.lastPathComponent) {
            try? fm.removeItem(at: file)
        }
        if changed { saveIndex() }
    }

    var songsFolder: URL { folder.appendingPathComponent("songs", isDirectory: true) }
    var coversFolder: URL { folder.appendingPathComponent("covers", isDirectory: true) }
    private var indexFile: URL { folder.appendingPathComponent("index.json") }

    // Oldest first.
    var groups: [DownloadGroup] { locked { groupList } }
    // By trackKey.
    var songs: [String: DownloadedSong] { locked { songMap } }

    func group(kind: DownloadKind, key: String) -> DownloadGroup? {
        return locked { groupList.first { $0.kind == kind && $0.key == key } }
    }

    // Adds a group, or updates one with the same id (new title/subtitle/thumb/trackKeys, keeps its addedAt and
    // place). Songs no longer listed by any group are deleted.
    func add(_ group: DownloadGroup) {
        locked {
            if let i = groupList.firstIndex(where: { $0.id == group.id }) {
                let old = groupList[i]
                groupList[i] = DownloadGroup(kind: old.kind, key: old.key, title: group.title, subtitle: group.subtitle,
                                             thumb: group.thumb, trackKeys: group.trackKeys, addedAt: old.addedAt)
            } else {
                groupList.append(group)
                // Oldest first (stable: ties keep their order).
                groupList = groupList.enumerated().sorted { a, b in
                    if a.element.addedAt != b.element.addedAt { return a.element.addedAt < b.element.addedAt }
                    return a.offset < b.offset
                }.map { $0.element }
            }
            deleteUnusedSongs()
            saveIndex()
        }
    }

    // Removes a group and deletes the song files no other group lists. Returns how many song files were deleted.
    // Covers stay (they are small and shared). Unknown group → 0.
    @discardableResult
    func remove(kind: DownloadKind, key: String) -> Int {
        return locked {
            guard let i = groupList.firstIndex(where: { $0.kind == kind && $0.key == key }) else { return 0 }
            groupList.remove(at: i)
            let deleted = deleteUnusedSongs()
            saveIndex()
            return deleted
        }
    }

    // Removes every group, song and cover.
    func removeAll() {
        locked {
            let fm = FileManager.default
            groupList = []
            songMap = [:]
            for dir in [songsFolder, coversFolder] {
                for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.removeItem(at: file)
                }
            }
            saveIndex()
        }
    }

    // DownloadPlan.missing over the saved groups and songs.
    func missing() -> [String] {
        return locked { DownloadPlan.missing(groups: groupList, done: Set(songMap.keys)) }
    }

    // Puts a finished song file into songs/ and records it. Moves `source` (keepSource false: a URLSession temp
    // file) or copies it (keepSource true: a SongCache file or a fake tone). Replaces an earlier file for the same
    // track. Returns false, and leaves `source` alone, when no group lists trackKey or the file cannot be placed.
    @discardableResult
    func store(trackKey: String, variantTag: String, fileExtension: String, from source: URL,
               keepSource: Bool = false) -> Bool {
        return locked {
            guard groupList.contains(where: { $0.trackKeys.contains(trackKey) }) else { return false }
            let fm = FileManager.default
            let name = Format.fnv1a64Hex("\(trackKey)|\(variantTag)") + "." + fileExtension
            let target = songsFolder.appendingPathComponent(name)
            try? fm.createDirectory(at: songsFolder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
            do {
                if keepSource {
                    try fm.copyItem(at: source, to: target)
                } else {
                    try fm.moveItem(at: source, to: target)
                }
            } catch {
                return false
            }
            let attributes = try? fm.attributesOfItem(atPath: target.path)
            let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            // An older file for this track under another name is no longer needed.
            if let old = songMap[trackKey], old.fileName != name {
                try? fm.removeItem(at: songsFolder.appendingPathComponent(old.fileName))
            }
            songMap[trackKey] = DownloadedSong(trackKey: trackKey, variantTag: variantTag, fileName: name, bytes: bytes)
            saveIndex()
            return true
        }
    }

    // The downloaded file for a track, or nil (also nil when the file has gone from disk).
    func file(forTrack trackKey: String) -> URL? {
        return locked {
            guard let song = songMap[trackKey] else { return nil }
            let url = songsFolder.appendingPathComponent(song.fileName)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    func progress(of group: DownloadGroup) -> DownloadProgress {
        return locked { DownloadPlan.progress(of: group, songs: songMap) }
    }

    // Bytes of all song files plus covers.
    var totalBytes: Int64 {
        return locked {
            var total = songMap.values.reduce(Int64(0)) { $0 + $1.bytes }
            let fm = FileManager.default
            for file in (try? fm.contentsOfDirectory(at: coversFolder, includingPropertiesForKeys: nil)) ?? [] {
                let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? NSNumber
                total += size?.int64Value ?? 0
            }
            return total
        }
    }

    // A saved cover for a server cover path, or nil.
    func coverFile(thumb: String) -> URL? {
        let url = coverURL(thumb)
        return locked { FileManager.default.fileExists(atPath: url.path) ? url : nil }
    }

    // Saves cover image bytes for a server cover path (overwrites).
    func storeCover(thumb: String, data: Data) {
        let url = coverURL(thumb)
        locked {
            try? FileManager.default.createDirectory(at: coversFolder, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: private helpers

    private func coverURL(_ thumb: String) -> URL {
        return coversFolder.appendingPathComponent(Format.fnv1a64Hex(thumb) + ".jpg")
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // Deletes song files no group lists and forgets them. Call with the lock held. Returns how many were deleted.
    @discardableResult
    private func deleteUnusedSongs() -> Int {
        let stale = DownloadPlan.unused(groups: groupList, songs: Array(songMap.values))
        for song in stale {
            try? FileManager.default.removeItem(at: songsFolder.appendingPathComponent(song.fileName))
            songMap[song.trackKey] = nil
        }
        return stale.count
    }

    // Writes index.json atomically. Call with the lock held (or from init).
    private func saveIndex() {
        let index = Index(groups: groupList, songs: Array(songMap.values))
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexFile, options: .atomic)
        }
    }
}
