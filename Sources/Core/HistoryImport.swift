import Foundation

// Batch 9b (B2): reads listening history exported from Spotify, Last.fm and ListenBrainz, matches it to the
// library and drops plays the history already has. Pure, no I/O (the caller reads files; HistoryStore saves).
// Desktop: secret_player/src/history_import.rs. Pinned in Tests/HistoryImportTests.swift.
enum HistoryImport {
    static let extensions = ["json", "jsonl", "csv"]
    /// Plays shorter than this are left out (counted in `short`).
    static let shortestMs = 30_000
    /// A play with no length is taken as this long.
    static let assumedMs = 180_000
    /// Stored seconds are clamped to 1...this.
    static let longestSeconds = 21_600
    /// An imported play this close (either side) to a play of the same track already in the history is the same play.
    static let samePlaySeconds = 120

    /// Reads one export file. Format by content:
    ///  - JSON array (or {"payload":{"listens":[..]}} / {"listens":[..]}), or JSON lines (one object per line):
    ///    * Spotify extended ("ts" + "ms_played"): ts = when the play ENDED (ImportTime.parse);
    ///      start = ts - ms_played; title "master_metadata_track_name", artist
    ///      "master_metadata_album_artist_name", album "master_metadata_album_album_name". No track name
    ///      (podcast episode) = skipped.
    ///    * Spotify yearly ("endTime" + "msPlayed"): "trackName", "artistName", no album; start = endTime - ms.
    ///    * ListenBrainz ("listened_at", seconds since 1970 = start): "track_metadata" {"track_name",
    ///      "artist_name", "release_name", "additional_info" {"duration_ms" or "duration" in seconds}}.
    ///  - Else CSV (Last.fm export; comma, or ";" when the first line has more ";" than ","): with headings
    ///    (an artist column "artist"/"artist name"/"artist_name", title "track"/"title"/"track name"/"track_name"/
    ///    "name", album "album"/"album name"/"album_name", time "date"/"time"/"timestamp"/"uts"/"utc_time"/
    ///    "date_text"), or headerless rows "artist,album,track,date". Time = start; no length.
    /// A play with ms < shortestMs counts in `short`; a row with no title or a time that will not read counts in
    /// `skipped`. A file that is none of these gives an empty result.
    static func parse(data: Data, fileName: String) -> HistoryParsed {
        _ = fileName // the format is told by the content, not the name
        let bytes = data
        // Skip a byte order mark and leading blanks to find the first real byte.
        var start = bytes.startIndex
        if bytes.count >= 3, bytes[start] == 0xEF, bytes[start + 1] == 0xBB, bytes[start + 2] == 0xBF { start += 3 }
        while start < bytes.endIndex, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[start]) { start += 1 }
        guard start < bytes.endIndex else { return HistoryParsed() }
        let first = bytes[start]
        var parsed = HistoryParsed()
        if first == UInt8(ascii: "[") || first == UInt8(ascii: "{") {
            let body = start == bytes.startIndex ? bytes : Data(bytes[start...])
            if let object = try? JSONSerialization.jsonObject(with: body) {
                if let list = object as? [Any] {
                    for item in list { if let row = item as? [String: Any] { addRow(row, to: &parsed) } }
                } else if let dict = object as? [String: Any] {
                    if let list = listens(in: dict) {
                        for item in list { if let row = item as? [String: Any] { addRow(row, to: &parsed) } }
                    } else {
                        addRow(dict, to: &parsed) // a JSON-lines file with a single line
                    }
                }
            } else if first == UInt8(ascii: "{") {
                // JSON lines: one object per line; a bad line is passed over.
                for line in body.split(separator: 0x0A) {
                    if let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] {
                        addRow(row, to: &parsed)
                    }
                }
            }
            return parsed
        }
        return csvPlays(Data(bytes[start...]))
    }

    // The list inside a ListenBrainz answer: {"payload":{"listens":[..]}} or {"listens":[..]}.
    private static func listens(in dict: [String: Any]) -> [Any]? {
        if let payload = dict["payload"] as? [String: Any], let list = payload["listens"] as? [Any] { return list }
        return dict["listens"] as? [Any]
    }

    private static func text(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let result = number.doubleValue
        return result.isFinite && abs(result) < 1e15 ? result : nil
    }

    // One JSON object: Spotify extended, Spotify yearly or a ListenBrainz listen. Anything else is ignored.
    private static func addRow(_ item: [String: Any], to parsed: inout HistoryParsed) {
        if item["ms_played"] != nil {
            let ms = number(item["ms_played"]).map { Int($0) }
            let ended = text(item["ts"]).flatMap(ImportTime.parse)
            addPlay(start: ended.map { $0.addingTimeInterval(-Double(ms ?? 0) / 1000) }, ms: ms,
                    title: text(item["master_metadata_track_name"]),
                    artist: text(item["master_metadata_album_artist_name"]),
                    album: text(item["master_metadata_album_album_name"]), to: &parsed)
        } else if item["msPlayed"] != nil {
            let ms = number(item["msPlayed"]).map { Int($0) }
            let ended = text(item["endTime"]).flatMap(ImportTime.parse)
            addPlay(start: ended.map { $0.addingTimeInterval(-Double(ms ?? 0) / 1000) }, ms: ms,
                    title: text(item["trackName"]), artist: text(item["artistName"]), album: nil, to: &parsed)
        } else if let meta = item["track_metadata"] as? [String: Any] {
            let info = meta["additional_info"] as? [String: Any]
            var ms = number(info?["duration_ms"]).map { Int($0) }
            if ms == nil, let seconds = number(info?["duration"]) { ms = Int(seconds * 1000) }
            let at = number(item["listened_at"]).map { Date(timeIntervalSince1970: $0) }
            addPlay(start: at, ms: ms, title: text(meta["track_name"]), artist: text(meta["artist_name"]),
                    album: text(meta["release_name"]), to: &parsed)
        }
    }

    // Shared ending: no title or time = skipped, too short = short, else a play.
    private static func addPlay(start: Date?, ms: Int?, title: String?, artist: String?, album: String?,
                                to parsed: inout HistoryParsed) {
        guard let title = title, let start = start else { parsed.skipped += 1; return }
        if let ms = ms, ms < shortestMs { parsed.short += 1; return }
        parsed.plays.append(ImportedPlay(start: start, title: title, artist: artist ?? "", album: album ?? "", ms: ms))
    }

    private static let artistColumns = ["artist", "artist name", "artist_name", "artistname"]
    private static let titleColumns = ["track", "title", "track name", "track_name", "trackname", "song", "name"]
    private static let albumColumns = ["album", "album name", "album_name", "release", "release_name"]
    private static let timeColumns = ["date", "time", "timestamp", "uts", "utc_time", "date_text", "listened_at",
                                      "played_at", "datetime", "scrobble time"]

    // Last.fm CSV: with a heading line, or headerless "artist,album,track,date".
    private static func csvPlays(_ data: Data) -> HistoryParsed {
        var parsed = HistoryParsed()
        let rows = csvRows(data)
        guard let top = rows.first else { return parsed }
        let names = top.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func column(_ wanted: [String]) -> Int? {
            for name in wanted { if let at = names.firstIndex(of: name) { return at } }
            return nil
        }
        let headed = column(artistColumns) != nil && column(titleColumns) != nil
        var artistAt = 0, albumAt: Int? = 1, titleAt = 2, timeAt: Int? = 3
        var body = rows[...]
        if headed {
            artistAt = column(artistColumns) ?? 0
            titleAt = column(titleColumns) ?? 2
            albumAt = column(albumColumns)
            timeAt = column(timeColumns)
            body = rows.dropFirst()
        } else if top.count < 4 {
            return parsed // not a history file
        }
        func cell(_ row: [String], _ at: Int?) -> String? {
            guard let at = at, at < row.count else { return nil }
            let trimmed = row[at].trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        for row in body {
            let time = cell(row, timeAt).flatMap(ImportTime.parse)
            addPlay(start: time, ms: nil, title: cell(row, titleAt), artist: cell(row, artistAt),
                    album: cell(row, albumAt), to: &parsed)
        }
        return parsed
    }

    // Splits CSV text into rows of cells. Delimiter: ";" when the first line has more of them than ",".
    // Quoted cells may hold the delimiter, line breaks and doubled quotes. Blank lines are skipped.
    private static func csvRows(_ data: Data) -> [[String]] {
        let bytes = [UInt8](data)
        let quote: UInt8 = 0x22, cr: UInt8 = 0x0D, lf: UInt8 = 0x0A
        var commas = 0, semis = 0
        for byte in bytes {
            if byte == lf { break }
            if byte == 0x2C { commas += 1 } else if byte == 0x3B { semis += 1 }
        }
        let delimiter: UInt8 = semis > commas ? 0x3B : 0x2C
        var rows: [[String]] = []
        var row: [String] = []
        var cell: [UInt8] = []
        var inQuotes = false
        var hasContent = false
        func endCell() { row.append(String(decoding: cell, as: UTF8.self)); cell.removeAll(keepingCapacity: true) }
        func endRow() {
            if hasContent { endCell(); rows.append(row) }
            row = []; cell.removeAll(keepingCapacity: true); hasContent = false
        }
        var i = 0
        while i < bytes.count {
            let byte = bytes[i]
            if inQuotes {
                if byte == quote {
                    if i + 1 < bytes.count, bytes[i + 1] == quote { cell.append(quote); i += 1 } else { inQuotes = false }
                } else {
                    cell.append(byte)
                }
            } else if byte == quote && cell.isEmpty {
                inQuotes = true; hasContent = true
            } else if byte == delimiter {
                endCell(); hasContent = true
            } else if byte == lf || byte == cr {
                if byte == cr, i + 1 < bytes.count, bytes[i + 1] == lf { i += 1 }
                endRow()
            } else {
                cell.append(byte); hasContent = true
            }
            i += 1
        }
        endRow()
        return rows
    }


    /// Matches and dedupes. Rules that must always hold:
    ///  - Track: titleKey(title) equal (ImportMatch.titleKey of the play's title, or of its part before " - ")
    ///    and ImportMatch.artistMatches; several: the first in `tracks`. None: counts in notInLibrary.
    ///  - Record: time = Int(start), track = key, album = albumKey, artist = track.artist,
    ///    seconds = (ms ?? assumedMs) / 1000 rounded, clamped 1...longestSeconds, imported = true.
    ///  - Already here: a record of the same track in `existing` (own or imported) whose time is within
    ///    samePlaySeconds; also a second play of the same track at the same time in this import. Counted in
    ///    alreadyHere, not returned.
    ///  - Output sorted by time (stable). Fast for 200,000 plays x 20,000 tracks x 100,000 existing: index
    ///    tracks by titleKey and existing times by track (sorted, binary search), never a nested scan.
    static func prepare(plays: [ImportedPlay], tracks: [Track], existing: [PlayRecord]) -> HistoryImportSummary {
        // Tracks grouped by titleKey, in library order.
        var byKey: [String: [Track]] = [:]
        var order: [String: Int] = [:]   // track key -> position in `tracks` (first wins)
        for (position, track) in tracks.enumerated() {
            byKey[ImportMatch.titleKey(track.title), default: []].append(track)
            if order[track.key] == nil { order[track.key] = position }
        }
        // Existing play times per track, sorted, so "is there one within 120 s" is a binary search.
        var seen: [String: [Int]] = [:]
        for record in existing { seen[record.track, default: []].append(record.time) }
        for key in Array(seen.keys) { seen[key]?.sort() }

        struct AskKey: Hashable { let title: String; let artist: String }
        var matched: [AskKey: Track?] = [:]   // the same song is asked many times: answer once
        func find(_ play: ImportedPlay) -> Track? {
            let ask = AskKey(title: play.title, artist: play.artist)
            if let known = matched[ask] { return known }
            var best: Track?
            var bestAt = Int.max
            for key in ImportMatch.titleKeys(play.title) {
                guard let group = byKey[key] else { continue }
                for track in group where ImportMatch.artistMatches(track, artist: play.artist) {
                    let at = order[track.key] ?? Int.max
                    if best == nil || at < bestAt { best = track; bestAt = at }
                    break // the group is in library order: its first match is its best
                }
            }
            matched[ask] = .some(best)
            return best
        }

        var summary = HistoryImportSummary()
        var added: [String: Set<Int>] = [:]   // track -> times already taken in this import
        var found: [(record: PlayRecord, order: Int)] = []
        for play in plays {
            guard let track = find(play) else { summary.notInLibrary += 1; continue }
            let time = Int(play.start.timeIntervalSince1970)
            if let times = seen[track.key], hasTime(times, within: samePlaySeconds, of: time) {
                summary.alreadyHere += 1
                continue
            }
            if !added[track.key, default: []].insert(time).inserted {
                summary.alreadyHere += 1
                continue
            }
            let ms = play.ms ?? assumedMs
            let rounded = ms / 1000 + (ms % 1000 >= 500 ? 1 : 0)
            let seconds = min(max(rounded, 1), longestSeconds)
            found.append((PlayRecord(time: time, track: track.key, album: track.albumKey, artist: track.artist,
                                     seconds: seconds, imported: true), found.count))
        }
        found.sort { $0.record.time != $1.record.time ? $0.record.time < $1.record.time : $0.order < $1.order }
        summary.records = found.map { $0.record }
        return summary
    }

    // True when a sorted list holds a time within `gap` of `time` (either side, gap included).
    private static func hasTime(_ sorted: [Int], within gap: Int, of time: Int) -> Bool {
        var low = 0, high = sorted.count
        while low < high {   // first element >= time - gap
            let mid = (low + high) / 2
            if sorted[mid] < time - gap { low = mid + 1 } else { high = mid }
        }
        return low < sorted.count && sorted[low] <= time + gap
    }
}

// Batch 9b (B2): the date forms history exports use. All UTC.
enum ImportTime {
    /// Reads: whole seconds since 1970 ("1612096496"; a number over 100,000,000,000 is milliseconds);
    /// "2021-01-31T12:34:56Z" (also with fractional seconds or "+00:00"); "2021-01-31 12:34" and
    /// "2021-01-31 12:34:56"; "31 Jan 2021 12:34"; "31 Jan 2021, 12:34". Years outside 1970...2200: nil.
    static func parse(_ text: String) -> Date? {
        let b = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        guard !b.isEmpty else { return nil }
        let seconds: Double
        if b.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
            // Only digits: seconds, or milliseconds when the number is huge.
            guard b.count <= 18, let value = Int(String(decoding: b, as: UTF8.self)) else { return nil }
            seconds = value > 100_000_000_000 ? Double(value) / 1000 : Double(value)
        } else if let value = isoSeconds(b) ?? namedSeconds(b) {
            seconds = value
        } else {
            return nil
        }
        guard seconds >= 0, seconds < lastSecond else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    // The end of the year 2200 (exclusive): later dates are not taken.
    private static let lastSecond = Double(daysFromCivil(2201, 1, 1)) * 86_400

    // Days since 1970-01-01 of a calendar date (proleptic Gregorian, no time zone).
    private static func daysFromCivil(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func daysIn(_ month: Int, _ year: Int) -> Int {
        if month == 2 { return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28 }
        return [4, 6, 9, 11].contains(month) ? 30 : 31
    }

    // A tiny reader over the bytes of the text.
    private struct Reader {
        let b: [UInt8]
        var i = 0
        var atEnd: Bool { i >= b.count }
        mutating func eat(_ c: Character) -> Bool {
            if i < b.count, b[i] == c.asciiValue! { i += 1; return true }
            return false
        }
        mutating func spaces() { while i < b.count, b[i] == 0x20 { i += 1 } }
        // Between `lo` and `hi` digits.
        mutating func digits(_ lo: Int, _ hi: Int) -> Int? {
            var n = 0, value = 0
            while i < b.count, n < hi, b[i] >= 0x30, b[i] <= 0x39 { value = value * 10 + Int(b[i] - 0x30); i += 1; n += 1 }
            return n >= lo ? value : nil
        }
        mutating func letters() -> String {
            let from = i
            while i < b.count, (b[i] | 0x20) >= 0x61, (b[i] | 0x20) <= 0x7A { i += 1 }
            return String(decoding: b[from..<i], as: UTF8.self).lowercased()
        }
    }

    // "12:34", "12:34:56", "12:34:56.789" -> seconds into the day.
    private static func clock(_ r: inout Reader) -> Double? {
        guard let hour = r.digits(1, 2), r.eat(":"), let minute = r.digits(2, 2) else { return nil }
        var second = 0
        var fraction = 0.0
        if r.eat(":") {
            guard let s = r.digits(2, 2) else { return nil }
            second = s
            if r.eat(".") || r.eat(",") {
                let from = r.i
                guard r.digits(1, 9) != nil else { return nil }
                fraction = Double("0." + String(decoding: r.b[from..<r.i], as: UTF8.self)) ?? 0
            }
        }
        guard hour < 24, minute < 60, second < 60 else { return nil }
        return Double(hour * 3600 + minute * 60 + second) + fraction
    }

    private static func dayCount(_ year: Int, _ month: Int, _ day: Int) -> Int? {
        guard (1970...2200).contains(year), (1...12).contains(month), day >= 1, day <= daysIn(month, year) else { return nil }
        return daysFromCivil(year, month, day)
    }

    // "2021-01-31T12:34:56Z", "...+02:00", "2021-01-31 12:34", "2021-01-31 12:34:56".
    private static func isoSeconds(_ bytes: [UInt8]) -> Double? {
        var r = Reader(b: bytes)
        guard let year = r.digits(4, 4), r.eat("-"), let month = r.digits(1, 2), r.eat("-"), let day = r.digits(1, 2),
              r.eat("T") || r.eat("t") || r.eat(" ") else { return nil }
        r.spaces()
        guard let days = dayCount(year, month, day), let time = clock(&r) else { return nil }
        var offset = 0.0
        if r.eat("Z") || r.eat("z") {
            // UTC
        } else if r.i < bytes.count, bytes[r.i] == 0x2B || bytes[r.i] == 0x2D {
            let sign = bytes[r.i] == 0x2D ? -1.0 : 1.0
            r.i += 1
            guard let hours = r.digits(2, 2) else { return nil }
            _ = r.eat(":")
            let minutes = r.digits(2, 2) ?? 0
            offset = sign * Double(hours * 3600 + minutes * 60)
        }
        r.spaces()
        guard r.atEnd else { return nil }
        return Double(days) * 86_400 + time - offset
    }

    // "31 Jan 2021 12:34", "31 Jan 2021, 12:34".
    private static func namedSeconds(_ bytes: [UInt8]) -> Double? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        var r = Reader(b: bytes)
        guard let day = r.digits(1, 2) else { return nil }
        r.spaces()
        guard let month = months.firstIndex(of: r.letters()) else { return nil }
        r.spaces()
        guard let year = r.digits(4, 4) else { return nil }
        _ = r.eat(",")
        r.spaces()
        guard let days = dayCount(year, month + 1, day), let time = clock(&r) else { return nil }
        r.spaces()
        guard r.atEnd else { return nil }
        return Double(days) * 86_400 + time
    }
}
