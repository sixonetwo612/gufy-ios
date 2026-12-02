import Foundation

// A tiny log that appends timestamped lines to a text file.
final class Log {
    // The shared log used by the app: Documents/gufy.log
    static let shared: Log = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return Log(fileURL: docs.appendingPathComponent("gufy.log"))
    }()

    let fileURL: URL
    private let maxBytes: Int
    private let lock = NSLock()

    init(fileURL: URL, maxBytes: Int = 1_000_000) {
        self.fileURL = fileURL
        self.maxBytes = maxBytes
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: Data())
        }
    }

    // Adds one line like "2026-11-30T12:00:00Z message".
    func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(stamp) \(message)\n"
        guard let bytes = line.data(using: .utf8) else { return }

        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(bytes)
            try? handle.close()
        } else {
            try? bytes.write(to: fileURL)
        }
        trimIfNeeded()
    }

    // Whole log as text (handy for tests).
    func readAll() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    // If the file is too big, drop the oldest half (starting at a line break).
    private func trimIfNeeded() {
        // Looking at the file size is cheap; the file is only read when it really is too big.
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? nil
        guard let size = size, size > maxBytes,
              let data = try? Data(contentsOf: fileURL), data.count > maxBytes else { return }
        var start = data.count / 2
        // Move forward to just after the next newline so no line is cut in half.
        while start < data.count && data[start] != 0x0A {
            start += 1
        }
        start += 1
        let kept = start < data.count ? data.subdata(in: start..<data.count) : Data()
        try? kept.write(to: fileURL)
    }
}
