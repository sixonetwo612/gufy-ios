import Foundation

// The on-disk cache of Apple Music motion covers, one file per album and shape.
//
// - `<name>.mp4`  : the finished video.
// - `<name>.nomotion` : "this album has no motion cover"; expires after 30 days so it is checked again later.
// The total size of the videos is limited; the oldest (least recently used) are deleted first.
// The name is a hash of the album id and shape, so no artist, album or address is in a file name.
final class MotionCache {
    enum Entry: Equatable {
        case file(URL)   // a finished video is on disk
        case noMotion    // checked recently: no motion cover
        case unknown     // never checked, or the check has expired
    }

    let folder: URL
    let maxBytes: Int
    let noneLifetime: TimeInterval
    private let now: () -> Date
    private let manager = FileManager.default

    init(folder: URL, maxBytes: Int = 300 * 1024 * 1024, noneLifetime: TimeInterval = 30 * 24 * 3600,
         now: @escaping () -> Date = { Date() }) {
        self.folder = folder
        self.maxBytes = maxBytes
        self.noneLifetime = noneLifetime
        self.now = now
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        // Half-finished downloads from an earlier run are no use.
        for file in files(ending: "part") { try? manager.removeItem(at: file) }
        // "No motion cover" markers from earlier builds were sometimes wrong (only the first edition
        // of an album was read), so they are dropped; those albums get one fresh try.
        for file in files(ending: "none") { try? manager.removeItem(at: file) }
    }

    // The folder the app uses.
    static func defaultFolder() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("motion", isDirectory: true)
    }

    func name(albumKey: String, kind: MotionKind) -> String {
        return Format.fnv1a64Hex("\(albumKey)|\(kind.rawValue)")
    }

    private func videoURL(_ name: String) -> URL { folder.appendingPathComponent(name + ".mp4") }
    private func noneURL(_ name: String) -> URL { folder.appendingPathComponent(name + ".nomotion") }

    // What is known about an album's cover. A hit counts as use, so a cover that keeps playing is evicted last.
    func lookup(albumKey: String, kind: MotionKind) -> Entry {
        let name = name(albumKey: albumKey, kind: kind)
        let video = videoURL(name)
        if manager.fileExists(atPath: video.path) {
            try? manager.setAttributes([.modificationDate: now()], ofItemAtPath: video.path)
            return .file(video)
        }
        let marker = noneURL(name)
        if let date = modified(marker) {
            if now().timeIntervalSince(date) < noneLifetime { return .noMotion }
            try? manager.removeItem(at: marker)
        }
        return .unknown
    }

    // A fresh path to download into. Once it is complete, hand it to `store`.
    func newTempFile() -> URL {
        return folder.appendingPathComponent(UUID().uuidString + ".part")
    }

    // Moves a finished download in as the album's video, then trims the cache. nil if the move fails.
    func store(movedFrom temp: URL, albumKey: String, kind: MotionKind) -> URL? {
        let target = videoURL(name(albumKey: albumKey, kind: kind))
        try? manager.removeItem(at: target)
        do {
            try manager.moveItem(at: temp, to: target)
        } catch {
            try? manager.removeItem(at: temp)
            return nil
        }
        try? manager.setAttributes([.modificationDate: now()], ofItemAtPath: target.path)
        evict(keeping: target)
        return target
    }

    // Remembers that an album has no motion cover of this shape.
    func storeNone(albumKey: String, kind: MotionKind) {
        let marker = noneURL(name(albumKey: albumKey, kind: kind))
        manager.createFile(atPath: marker.path, contents: Data())
        try? manager.setAttributes([.modificationDate: now()], ofItemAtPath: marker.path)
    }

    // Deletes the oldest videos until the total is within the limit. `keeping` is never deleted.
    func evict(keeping: URL? = nil) {
        var videos: [(url: URL, date: Date, size: Int)] = []
        var total = 0
        for file in files(ending: "mp4") {
            let size = sizeOf(file)
            total += size
            videos.append((file, modified(file) ?? .distantPast, size))
        }
        guard total > maxBytes else { return }
        for video in videos.sorted(by: { $0.date < $1.date }) {
            if total <= maxBytes { break }
            if let keep = keeping, keep.path == video.url.path { continue }
            try? manager.removeItem(at: video.url)
            total -= video.size
        }
    }

    // Total size of the stored videos (for tests and the log).
    func totalBytes() -> Int {
        return files(ending: "mp4").reduce(0) { $0 + sizeOf($1) }
    }

    private func sizeOf(_ url: URL) -> Int {
        let attributes = try? manager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.intValue ?? 0
    }

    private func modified(_ url: URL) -> Date? {
        return (try? manager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func files(ending ext: String) -> [URL] {
        let all = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == ext }
    }
}
