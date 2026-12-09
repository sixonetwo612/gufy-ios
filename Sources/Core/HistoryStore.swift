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
        // Batch 9b: how many of `plays` / `seconds` came from imported plays (nil = none), so "Remove imported
        // plays" can take them out of the archive again. Always <= plays / seconds.
        var importedPlays: Int? = nil
        var importedSeconds: Int? = nil
    }
    var rows: [Row] = []
    var days: [String] = []      // "yyyy-MM-dd", sorted, no repeats
    // Batch 9b: days in `days` that only imported plays gave (sorted, nil = none). A day leaves this list as soon as
    // one of the app's own plays is folded into it; removing imported plays drops these days from `days`.
    var importedDays: [String]? = nil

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

    // Batch 9b (B2). Adds imported plays (every record has `imported == true`). Rules that must always hold:
    //  - history.jsonl stays in time order (compact() reads only its first line): the new records are merged into
    //    the file by time (equal times: the plays already there first), and the file is written once, atomically.
    //  - Nothing already in the file changes or is lost; own lines are written back byte for byte as decoded+encoded.
    //  - Afterwards compact(now:) runs, so imported plays older than keepDays go to the archive like any other play
    //    (merge counts them in importedPlays/importedSeconds/importedDays).
    func addImported(_ records: [PlayRecord], now: Date, calendar: Calendar = .current) {
        guard !records.isEmpty else { return }
        // New records oldest first; equal times keep their given order.
        let fresh = records.enumerated()
            .sorted { $0.element.time != $1.element.time ? $0.element.time < $1.element.time : $0.offset < $1.offset }
            .map { $0.element }
        let old = readRecords()
        var merged: [PlayRecord] = []
        merged.reserveCapacity(old.count + fresh.count)
        var a = 0, b = 0
        while a < old.count || b < fresh.count {
            // Equal times: the plays already in the file go first.
            if b >= fresh.count || (a < old.count && old[a].time <= fresh[b].time) {
                merged.append(old[a]); a += 1
            } else {
                merged.append(fresh[b]); b += 1
            }
        }
        writeRecords(merged)
        compact(now: now, calendar: calendar)
    }

    // Replaces history.jsonl with these records, in one atomic write.
    private func writeRecords(_ records: [PlayRecord]) {
        let encoder = JSONEncoder()
        var data = Data()
        for record in records {
            if let line = try? encoder.encode(record) {
                data.append(line)
                data.append(0x0A)
            }
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: historyFile, options: .atomic)
    }

    // Batch 9b (B2). Takes every imported play out again: drops `imported == true` lines from history.jsonl
    // (one atomic write), subtracts importedPlays/importedSeconds from archive rows (a row left with 0 plays goes),
    // removes `importedDays` from `days` and clears it. Returns how many plays were removed (file + archive).
    func removeImported() -> Int {
        var removed = 0
        let all = readRecords()
        let own = all.filter { $0.imported != true }
        if own.count != all.count {
            removed += all.count - own.count
            writeRecords(own)
        }
        var archive = readArchive()
        let hasImportedRows = archive.rows.contains { ($0.importedPlays ?? 0) > 0 || ($0.importedSeconds ?? 0) > 0 }
        if hasImportedRows || archive.importedDays != nil {
            var rows: [HistoryArchive.Row] = []
            for var row in archive.rows {
                let plays = row.importedPlays ?? 0
                removed += plays
                row.plays = max(0, row.plays - plays)
                row.seconds = max(0, row.seconds - (row.importedSeconds ?? 0))
                row.importedPlays = nil
                row.importedSeconds = nil
                if row.plays > 0 { rows.append(row) }
            }
            archive.rows = rows
            let drop = Set(archive.importedDays ?? [])
            archive.days = archive.days.filter { !drop.contains($0) }
            archive.importedDays = nil
            if let data = try? JSONEncoder().encode(archive) {
                try? data.write(to: archiveFile, options: .atomic)
            }
        }
        return removed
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
    // Batch 9b (B2): an imported record also adds to the row's importedPlays/importedSeconds, and its day joins
    // importedDays when that day was not in `days` before; an own record's day leaves importedDays.
    static func merge(archive: HistoryArchive, old: [PlayRecord], calendar: Calendar) -> HistoryArchive {
        var result = archive
        var index: [String: Int] = [:]
        for (i, row) in result.rows.enumerated() { index[row.track] = i }
        var days = Set(result.days)
        var importedDays = Set(result.importedDays ?? [])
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
                if record.imported == true {
                    result.rows[at].importedPlays = (result.rows[at].importedPlays ?? 0) + 1
                    result.rows[at].importedSeconds = (result.rows[at].importedSeconds ?? 0) + record.seconds
                }
            } else {
                index[record.track] = result.rows.count
                let isImported = record.imported == true
                result.rows.append(.init(track: record.track, album: record.album, artist: record.artist,
                                         plays: 1, seconds: record.seconds, first: record.time,
                                         importedPlays: isImported ? 1 : nil,
                                         importedSeconds: isImported ? record.seconds : nil))
            }
            let day = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(record.time)))
            if record.imported == true {
                // A day only imported plays gave is remembered, so removing them can take the day out again.
                if !days.contains(day) { importedDays.insert(day) }
            } else {
                importedDays.remove(day)
            }
            days.insert(day)
        }
        result.days = days.sorted()
        result.importedDays = importedDays.isEmpty ? nil : importedDays.sorted()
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
