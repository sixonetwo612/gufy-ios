import Foundation

// Small pure helpers for the download engine (no network, no files). Unit tested in Tests/DownloadQueueTests.swift.

// What one background download task carries in its taskDescription, so the song can be put in the right place even
// when the app was closed meanwhile. Never logged.
struct DownloadTaskInfo: Codable, Equatable {
    let trackKey: String
    let variantTag: String      // PlaybackVariant.tag
    let fileExtension: String

    // The text for URLSessionTask.taskDescription.
    func encoded() -> String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // Reads it back. Nil for nil, empty or damaged text.
    static func decode(_ text: String?) -> DownloadTaskInfo? {
        guard let text = text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DownloadTaskInfo.self, from: data)
    }
}

enum DownloadQueue {
    // The songs to fetch now, in order: the missing ones minus those that failed earlier in this app run.
    // Example: missing ["1","2","3"], failed ["2"] → ["1","3"].
    static func candidates(missing: [String], failed: Set<String>) -> [String] {
        return missing.filter { !failed.contains($0) }
    }

    // True when a running download is no longer wanted (its song is not in the missing list any more).
    static func isStale(running: String, missing: [String]) -> Bool {
        return !missing.contains(running)
    }

    // True for an HTTP status that means "here is the file".
    static func isSuccess(status: Int) -> Bool {
        return (200..<300).contains(status)
    }
}
