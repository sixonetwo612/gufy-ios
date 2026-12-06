import Foundation

// Old plays squeezed into totals: one row per song, plus the days that had a play
// (so streaks still work). Plays older than two years end up here.
struct HistoryArchive: Codable, Equatable {
    struct Row: Codable, Equatable {
        var track: String
        var album: String
        var artist: String
        var plays: Int
        var seconds: Int
        // Earliest play of this song folded in (seconds since 1970). nil in rows written before batch 7: their first
        // play is unknown ("over 2 years ago") and stays unknown, even when newer plays are folded in later.
        var first: Int? = nil
    }
    var rows: [Row] = []
    var days: [String] = []      // "yyyy-MM-dd", sorted, no repeats

    var plays: Int { rows.reduce(0) { $0 + $1.plays } }
    var seconds: Int { rows.reduce(0) { $0 + $1.seconds } }
}

struct HistorySnapshot {
    var records: [PlayRecord]
    var archive: HistoryArchive
}

// The listening history as two small files in Application Support/Gufy:
// `history.jsonl` (one JSON line per play, appended in batches) and `history-archive.json`.
// Everything here runs on the actor, so the main thread never waits for the disk.
actor HistoryStore {
    static let keepDays = 730

    private let folder: URL
    private var historyFile: URL { folder.appendingPathComponent("history.jsonl") }
    private var archiveFile: URL { folder.appendingPathComponent("history-archive.json") }

    init(folder: URL) {
        self.folder = folder
    }

    // Adds a batch of plays to the end of the file (one write for the whole batch).
    func append(_ batch: [PlayRecord]) {
        guard !batch.isEmpty else { return }
        let encoder = JSONEncoder()
        var data = Data()
        for record in batch {
            if let line = try? encoder.encode(record) {
                data.append(line)
                data.append(0x0A)
            }
        }
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if !manager.fileExists(atPath: historyFile.path) {
            try? data.write(to: historyFile, options: .atomic)
            return
        }
        guard let handle = try? FileHandle(forWritingTo: historyFile) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    func snapshot() -> HistorySnapshot {
        return HistorySnapshot(records: readRecords(), archive: readArchive())
    }

    // Moves plays older than `keepDays` into the archive. Cheap when nothing is old:
    // the file is in time order, so only its first line is looked at.
    func compact(now: Date, calendar: Calendar = .current, keepDays: Int = HistoryStore.keepDays) {
        let cutoff = Int(now.timeIntervalSince1970) - keepDays * 86_400
        guard let first = firstRecord(), first.time < cutoff else { return }
        let all = readRecords()
        let old = all.filter { $0.time < cutoff }
        let recent = all.filter { $0.time >= cutoff }
        let merged = HistoryStore.merge(archive: readArchive(), old: old, calendar: calendar)
        guard let archiveData = try? JSONEncoder().encode(merged) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? archiveData.write(to: archiveFile, options: .atomic)
        let encoder = JSONEncoder()
        var data = Data()
        for record in recent {
            if let line = try? encoder.encode(record) {
                data.append(line)
                data.append(0x0A)
            }
        }
        try? data.write(to: historyFile, options: .atomic)
    }

    // Adds old plays to an archive (pure, so it can be tested).
    static func merge(archive: HistoryArchive, old: [PlayRecord], calendar: Calendar) -> HistoryArchive {
        var result = archive
        var index: [String: Int] = [:]
        for (i, row) in result.rows.enumerated() { index[row.track] = i }
        var days = Set(result.days)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for record in old {
            if let at = index[record.track] {
                result.rows[at].plays += 1
                result.rows[at].seconds += record.seconds
                if let first = result.rows[at].first { result.rows[at].first = min(first, record.time) }
            } else {
                index[record.track] = result.rows.count
                result.rows.append(.init(track: record.track, album: record.album, artist: record.artist,
                                         plays: 1, seconds: record.seconds, first: record.time))
            }
            days.insert(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(record.time))))
        }
        result.days = days.sorted()
        return result
    }

    private func readRecords() -> [PlayRecord] {
        guard let data = try? Data(contentsOf: historyFile) else { return [] }
        let decoder = JSONDecoder()
        var result: [PlayRecord] = []
        for line in data.split(separator: 0x0A) {
            if let record = try? decoder.decode(PlayRecord.self, from: Data(line)) {
                result.append(record)
            }
        }
        return result
    }

    private func firstRecord() -> PlayRecord? {
        guard let handle = try? FileHandle(forReadingFrom: historyFile) else { return nil }
        defer { try? handle.close() }
        guard let chunk = try? handle.read(upToCount: 400),
              let line = chunk.split(separator: 0x0A).first else { return nil }
        return try? JSONDecoder().decode(PlayRecord.self, from: Data(line))
    }

    private func readArchive() -> HistoryArchive {
        guard let data = try? Data(contentsOf: archiveFile),
              let archive = try? JSONDecoder().decode(HistoryArchive.self, from: data) else {
            return HistoryArchive()
        }
        return archive
    }
}
