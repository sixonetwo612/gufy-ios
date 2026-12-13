import Foundation

// The saved list of downloaded albums and playlists, and their song and cover files.
// Folder layout: <folder>/index.json (groups + songs), <folder>/songs/<fnv1a64Hex("trackKey|tag")>.<ext>,
// <folder>/covers/<fnv1a64Hex(thumb)>.jpg, <folder>/motion/<hash>.mp4 (kept moving covers, see DownloadMotionPlan), <folder>/masks/<hash>-<rate>.gmb (kept stem mixer masks, see DownloadMaskPlan). The folder is excluded from iCloud backup.
// Thread safe (one lock); every change rewrites index.json atomically. A song listed in the index whose file is
// missing on disk is dropped when the store loads. Never logs names, keys or paths.
final class DownloadStore: @unchecked Sendable {
    let folder: URL

    // What index.json holds.
    private struct Index: Codable {
        var groups: [DownloadGroup]
        var songs: [DownloadedSong]
        var auto: [String]?      // songs kept automatically (Batch 8); missing in older files
        var masks: [String: MaskNote]?   // stem mixer masks per trackKey; missing in older files
    }

    // What is known about one downloaded song's masks: the file's name, or when the server had none.
    struct MaskNote: Codable, Equatable {
        var name: String?
        var notReadyAt: Date?
    }

    private let lock = NSLock()
    private var groupList: [DownloadGroup] = []
    private var songMap: [String: DownloadedSong] = [:]   // by trackKey
    private var autoSet = Set<String>()                   // songs kept automatically (liked / recently played)
    private var maskNotes: [String: MaskNote] = [:]       // by trackKey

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
        try? fm.createDirectory(at: motionFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: masksFolder, withIntermediateDirectories: true)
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
        autoSet = Set(loaded.auto ?? [])
        maskNotes = loaded.masks ?? [:]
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
        // Mask notes of songs that are gone, and mask files nobody lists, are not needed.
        for key in maskNotes.keys where songMap[key] == nil { maskNotes[key] = nil; changed = true }
        pruneMasks()
        if changed { saveIndex() }
        // Kept moving covers of albums that are no longer downloaded (or half-copied files) are not needed.
        pruneMotion()
    }

    var songsFolder: URL { folder.appendingPathComponent("songs", isDirectory: true) }
    var coversFolder: URL { folder.appendingPathComponent("covers", isDirectory: true) }
    var motionFolder: URL { folder.appendingPathComponent("motion", isDirectory: true) }
    // Kept stem mixer masks (see DownloadMaskPlan). Never evicted; MaskStore falls back to this folder.
    var masksFolder: URL { folder.appendingPathComponent("masks", isDirectory: true) }
    private var indexFile: URL { folder.appendingPathComponent("index.json") }

    // Oldest first.
    var groups: [DownloadGroup] { locked { groupList } }
    // By trackKey.
    var songs: [String: DownloadedSong] { locked { songMap } }

    // Songs kept automatically (not asked for by album or playlist). A song may also be in a group.
    var autoKeys: Set<String> { locked { autoSet } }

    // Replaces the auto set. Files nobody lists any more (no group, not auto) are deleted; returns how many.
    @discardableResult
    func setAuto(_ keys: Set<String>) -> Int {
        return locked {
            autoSet = keys
            let deleted = deleteUnusedSongs()
            saveIndex()
            return deleted
        }
    }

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
    // Covers stay (they are small and shared). Its kept moving covers go unless another album group still needs them.
    // Unknown group → 0.
    @discardableResult
    func remove(kind: DownloadKind, key: String) -> Int {
        return locked {
            guard let i = groupList.firstIndex(where: { $0.kind == kind && $0.key == key }) else { return 0 }
            groupList.remove(at: i)
            let deleted = deleteUnusedSongs()
            pruneMotion()
            saveIndex()
            return deleted
        }
    }

    // Removes every group, song, cover and kept moving cover.
    func removeAll() {
        locked {
            let fm = FileManager.default
            groupList = []
            autoSet = []
            songMap = [:]
            maskNotes = [:]
            for dir in [songsFolder, coversFolder, motionFolder, masksFolder] {
                for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.removeItem(at: file)
                }
            }
            saveIndex()
        }
    }

    // DownloadPlan.missing over the saved groups and songs.
    func missing() -> [String] {
        return locked { DownloadPlan.missing(groups: listing(), done: Set(songMap.keys)) }
    }

    // Puts a finished song file into songs/ and records it. Moves `source` (keepSource false: a URLSession temp
    // file) or copies it (keepSource true: a SongCache file or a fake tone). Replaces an earlier file for the same
    // track. Returns false, and leaves `source` alone, when no group lists trackKey or the file cannot be placed.
    @discardableResult
    func store(trackKey: String, variantTag: String, fileExtension: String, from source: URL,
               keepSource: Bool = false) -> Bool {
        return locked {
            guard listing().contains(where: { $0.trackKeys.contains(trackKey) }) else { return false }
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

    // True when the downloaded file for this track is the untouched Original (not a smaller copy).
    func isOriginal(forTrack trackKey: String) -> Bool {
        return locked {
            guard let song = songMap[trackKey], song.variantTag == PlaybackVariant.original.tag else { return false }
            let url = songsFolder.appendingPathComponent(song.fileName)
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    func progress(of group: DownloadGroup) -> DownloadProgress {
        return locked { DownloadPlan.progress(of: group, songs: songMap) }
    }

    // Bytes of all song files plus covers plus kept moving covers plus kept masks.
    var totalBytes: Int64 {
        return locked { () -> Int64 in
            var sizes = songMap.values.map { $0.bytes }
            sizes += fileSizes(in: coversFolder)
            sizes += fileSizes(in: motionFolder)
            sizes += fileSizes(in: masksFolder)
            return DownloadMotionPlan.totalBytes(sizes)
        }
    }

    // MARK: kept moving covers

    // What is known about an album's moving cover of one shape.
    func motionState(albumKey: String, kind: MotionKind, now: Date = Date()) -> MotionKeepState {
        return locked { () -> MotionKeepState in
            let fm = FileManager.default
            let video = motionFolder.appendingPathComponent(DownloadMotionPlan.videoName(albumKey: albumKey, kind: kind))
            if fm.fileExists(atPath: video.path) { return .kept }
            let note = motionFolder.appendingPathComponent(DownloadMotionPlan.noneName(albumKey: albumKey, kind: kind))
            if let date = (try? fm.attributesOfItem(atPath: note.path))?[.modificationDate] as? Date {
                if !DownloadMotionPlan.noneExpired(markedAt: date, now: now) { return .noneFound }
                try? fm.removeItem(at: note)
            }
            return .missing
        }
    }

    // The kept video for an album, or nil. Needs no network.
    func motionFile(albumKey: String, kind: MotionKind) -> URL? {
        let url = motionFolder.appendingPathComponent(DownloadMotionPlan.videoName(albumKey: albumKey, kind: kind))
        return locked { FileManager.default.fileExists(atPath: url.path) ? url : nil }
    }

    // Copies a finished video in as the album's kept video. False (nothing kept) when no album group lists this
    // album any more or the copy fails.
    @discardableResult
    func keepMotion(albumKey: String, kind: MotionKind, copying source: URL) -> Bool {
        return locked { () -> Bool in
            guard groupList.contains(where: { $0.kind == .album && $0.key == albumKey }) else { return false }
            let fm = FileManager.default
            try? fm.createDirectory(at: motionFolder, withIntermediateDirectories: true)
            let target = motionFolder.appendingPathComponent(DownloadMotionPlan.videoName(albumKey: albumKey, kind: kind))
            // Copy under a temporary name first, so a half-copied file is never taken for a video.
            let temp = motionFolder.appendingPathComponent(UUID().uuidString + ".part")
            do {
                try fm.copyItem(at: source, to: temp)
                try? fm.removeItem(at: target)
                try fm.moveItem(at: temp, to: target)
            } catch {
                try? fm.removeItem(at: temp)
                return false
            }
            let note = motionFolder.appendingPathComponent(DownloadMotionPlan.noneName(albumKey: albumKey, kind: kind))
            try? fm.removeItem(at: note)
            return true
        }
    }

    // Remembers that this album has no moving cover of this shape (so it is not looked for again for 30 days).
    func markNoMotion(albumKey: String, kind: MotionKind) {
        locked {
            guard groupList.contains(where: { $0.kind == .album && $0.key == albumKey }) else { return }
            let note = motionFolder.appendingPathComponent(DownloadMotionPlan.noneName(albumKey: albumKey, kind: kind))
            try? FileManager.default.createDirectory(at: motionFolder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: note.path, contents: Data())
        }
    }

    // MARK: kept stem mixer masks

    // What is known about a downloaded song's masks.
    func maskState(trackKey: String, now: Date = Date()) -> MaskKeepState {
        return locked { () -> MaskKeepState in
            guard let note = maskNotes[trackKey] else { return .missing }
            if let name = note.name {
                let url = masksFolder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) { return .kept }
            }
            if let date = note.notReadyAt, !DownloadMaskPlan.noteExpired(markedAt: date, now: now) {
                return .notReadyRecent
            }
            return .missing
        }
    }

    // Saves a mask file (GMB1 bytes) for a downloaded song as <hash>-<rate>.gmb. False when the song is not
    // downloaded, the hash is not a plain name, or the write fails.
    @discardableResult
    func keepMask(trackKey: String, hash: String, rate: Int, data: Data) -> Bool {
        return locked { () -> Bool in
            guard songMap[trackKey] != nil, !hash.isEmpty,
                  hash.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return false }
            let name = "\(hash)-\(rate).gmb"
            try? FileManager.default.createDirectory(at: masksFolder, withIntermediateDirectories: true)
            do {
                try data.write(to: masksFolder.appendingPathComponent(name), options: .atomic)
            } catch {
                return false
            }
            maskNotes[trackKey] = MaskNote(name: name, notReadyAt: nil)
            pruneMasks()
            saveIndex()
            return true
        }
    }

    // Remembers that this song's masks were not available (looked for again after a day).
    func markMaskNotReady(trackKey: String, now: Date = Date()) {
        locked {
            guard songMap[trackKey] != nil else { return }
            maskNotes[trackKey] = MaskNote(name: nil, notReadyAt: now)
            saveIndex()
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

    private func fileSizes(in dir: URL) -> [Int64] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).map {
            ((try? fm.attributesOfItem(atPath: $0.path))?[.size] as? NSNumber)?.int64Value ?? 0
        }
    }

    // The groups plus one made-up group for the auto songs, so the fetch and delete rules treat them like any
    // other listed song. Call with the lock held. The made-up group is never shown or saved.
    private func listing() -> [DownloadGroup] {
        guard !autoSet.isEmpty else { return groupList }
        let auto = DownloadGroup(kind: .playlist, key: "gufy.auto", title: "", subtitle: "", thumb: nil,
                                 trackKeys: autoSet.sorted(), addedAt: Date.distantFuture)
        return groupList + [auto]
    }

    // Deletes kept moving-cover files no album group wants. Call with the lock held (or from init).
    private func pruneMotion() {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(at: motionFolder, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.lastPathComponent }
        for name in DownloadMotionPlan.unusedFiles(onDisk: names, groups: groupList) {
            try? fm.removeItem(at: motionFolder.appendingPathComponent(name))
        }
    }

    // Deletes mask files no downloaded song lists. Call with the lock held (or from init).
    private func pruneMasks() {
        let fm = FileManager.default
        let wanted = Set(maskNotes.values.compactMap { $0.name })
        for file in (try? fm.contentsOfDirectory(at: masksFolder, includingPropertiesForKeys: nil)) ?? [] {
            if !wanted.contains(file.lastPathComponent) { try? fm.removeItem(at: file) }
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // Deletes song files no group lists and forgets them. Call with the lock held. Returns how many were deleted.
    @discardableResult
    private func deleteUnusedSongs() -> Int {
        let stale = DownloadPlan.unused(groups: listing(), songs: Array(songMap.values))
        for song in stale {
            try? FileManager.default.removeItem(at: songsFolder.appendingPathComponent(song.fileName))
            songMap[song.trackKey] = nil
            maskNotes[song.trackKey] = nil
        }
        pruneMasks()
        return stale.count
    }

    // Writes index.json atomically. Call with the lock held (or from init).
    private func saveIndex() {
        let index = Index(groups: groupList, songs: Array(songMap.values), auto: autoSet.sorted(), masks: maskNotes)
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexFile, options: .atomic)
        }
    }
}
