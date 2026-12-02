import Foundation

// Pure rules for keeping moving covers with downloaded albums (no files, no network).
// Unit tested in Tests/DownloadMotionPlanTests.swift.
//
// The videos live in <Downloads folder>/motion/. A file name is only a hash, so no artist or album text is on disk:
//   <hash>.mp4       the kept video
//   <hash>.nomotion  "looked for it, this album has none" (checked again after 30 days)

// What the keep folder knows about one album and shape.
enum MotionKeepState: Equatable {
    case kept         // the video is in the folder
    case noneFound    // looked recently: no moving cover exists
    case missing      // not looked yet (or the "none" note expired)
}

// One video still to be fetched and kept.
struct MotionKeepJob: Equatable {
    let albumKey: String
    let artist: String
    let title: String
    let kind: MotionKind
}

enum DownloadMotionPlan {
    // How long a "none found" note counts.
    static let noneLifetime: TimeInterval = 30 * 24 * 3600

    // The file name (without extension): a hash of the album key and shape.
    static func baseName(albumKey: String, kind: MotionKind) -> String {
        return Format.fnv1a64Hex("keep|\(albumKey)|\(kind.rawValue)")
    }

    static func videoName(albumKey: String, kind: MotionKind) -> String {
        return baseName(albumKey: albumKey, kind: kind) + ".mp4"
    }

    static func noneName(albumKey: String, kind: MotionKind) -> String {
        return baseName(albumKey: albumKey, kind: kind) + ".nomotion"
    }

    // True when a "none found" note written at `markedAt` is too old to trust.
    static func noneExpired(markedAt: Date, now: Date) -> Bool {
        return now.timeIntervalSince(markedAt) >= noneLifetime
    }

    // The next video to fetch, or nil when there is nothing to do. One job at a time.
    // - only album groups count (a playlist spans many albums);
    // - only groups whose songs are all downloaded (`isComplete`);
    // - a shape that is already kept, or known to have none, is skipped;
    // - `tried` holds the video names already attempted in this app run, so a failure is not retried in a loop.
    // Groups are looked at in the given order (oldest first), shapes in the order of `kinds`.
    static func nextJob(groups: [DownloadGroup], kinds: [MotionKind], isComplete: (DownloadGroup) -> Bool,
                        state: (_ albumKey: String, _ kind: MotionKind) -> MotionKeepState,
                        tried: Set<String>) -> MotionKeepJob? {
        for group in groups where group.kind == .album && isComplete(group) {
            for kind in kinds {
                if state(group.key, kind) != .missing { continue }
                if tried.contains(videoName(albumKey: group.key, kind: kind)) { continue }
                return MotionKeepJob(albumKey: group.key, artist: group.subtitle, title: group.title, kind: kind)
            }
        }
        return nil
    }

    // Every file name the saved groups want to keep: both shapes of each album group, video and "none" note.
    static func wantedNames(groups: [DownloadGroup]) -> Set<String> {
        var names = Set<String>()
        for group in groups where group.kind == .album {
            for kind in MotionKind.allCases {
                names.insert(videoName(albumKey: group.key, kind: kind))
                names.insert(noneName(albumKey: group.key, kind: kind))
            }
        }
        return names
    }

    // The files on disk that no group wants any more (to delete). An album still wanted by another group keeps its files.
    static func unusedFiles(onDisk: [String], groups: [DownloadGroup]) -> [String] {
        let wanted = wantedNames(groups: groups)
        return onDisk.filter { !wanted.contains($0) }
    }

    // The total of the given file sizes.
    static func totalBytes(_ sizes: [Int64]) -> Int64 {
        return sizes.reduce(0, +)
    }
}
