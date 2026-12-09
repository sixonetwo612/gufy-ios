import Foundation

// Batch 9b (B1): reads a playlist from a file or pasted text. Pure, no I/O (the caller reads the file).
// Desktop: secret_player/src/playlist_import.rs (CSV/TSV, M3U, plain lines). New here: Spotify JSON,
// Apple Music XML, YouTube detection. Pinned in Tests/PlaylistImportTests.swift.
enum PlaylistImport {
    /// File extensions the picker offers.
    static let extensions = ["csv", "tsv", "txt", "m3u", "m3u8", "json", "xml"]

    /// Reads one file. Text: UTF-8, UTF-8 with BOM, UTF-16 LE/BE with BOM (Apple Music's .txt export is UTF-16).
    /// Format, first match wins:
    ///  1. JSON with "playlists": Spotify account data (Playlist1.json):
    ///     {"playlists":[{"name":..,"items":[{"track":{"trackName","artistName","albumName"}}]}]}; items without
    ///     a "track" (episodes) are skipped. One list per playlist.
    ///  2. XML plist (Apple Music / iTunes "Export Playlist" or Library.xml): "Tracks" dict of {Name, Artist,
    ///     Album, Total Time (ms)}; "Playlists" array of {Name, Playlist Items:[{Track ID}]}, in that order. Lists
    ///     with the plist keys "Master" or "Distinguished Kind" are skipped. No playlists: one list of all tracks.
    ///  3. M3U: extension m3u/m3u8 or text starting "#EXTM3U". "#EXTINF:<secs>,<Artist - Title>" gives the
    ///     length and the name (ImportText.splitLine); the next non-# non-blank line is `path`. A path without EXTINF:
    ///     the title is the file name without folder and extension. List name = file name without extension.
    ///  4. Table: the first line has a title heading and an artist heading (lowercased, trimmed, quotes off).
    ///     Tab-separated when the first line has a tab, else comma (CSVTable rules for quotes).
    ///     Title headings: "track name", "title", "song", "song name", "name", "track", "song title".
    ///     Artist: "artist name(s)", "artist name", "artist", "artists", "artist(s)", "artist name 1".
    ///     Album: "album name", "album", "album title". Length (ImportText.seconds; ms when the heading has
    ///     "ms"): "track duration (ms)", "duration (ms)", "duration_ms", "duration", "length", "time".
    ///     Playlist: "playlist name", "playlist": one list per distinct name in first-seen order, else one list
    ///     named after the file. Rows without a title are skipped.
    ///     A table with a "video id" heading and no title heading is a YouTube Takeout playlist: throw .youTubeIdsOnly.
    ///  5. Anything else: plain lines (parse(text:name:)).
    /// Throws .empty when no song was read.
    static func parse(data: Data, fileName: String) throws -> [ImportedList] {
        let text = decodeText(data)
        let name = baseName(fileName)
        let ext = (fileName as NSString).pathExtension.lowercased()
        var lists: [ImportedList]? = readSpotifyJSON(text, fallbackName: name)
            ?? readAppleXML(text, fallbackName: name)
        if lists == nil { lists = try readText(text, name: name, ext: ext) }
        let result = (lists ?? []).filter { !$0.songs.isEmpty }
        if result.isEmpty { throw PlaylistImportError.empty }
        return result
    }

    /// Pasted text: one song per line through ImportText.splitLine. A text that looks like a table (rule 4) or
    /// M3U (rule 3) is read as one. Returns one list named `name`, or [] when no song was read.
    static func parse(text: String, name: String) -> [ImportedList] {
        let lists = (try? readText(text, name: name, ext: "")) ?? []
        return lists.filter { !$0.songs.isEmpty }
    }

    /// The text of a file, by its BOM (UTF-8 / UTF-16 LE / UTF-16 BE), else UTF-8, else Latin-1. BOM removed.
    static func decodeText(_ data: Data) -> String {
        let bytes = [UInt8](data)
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            return String(decoding: bytes[3...], as: UTF8.self)
        }
        if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
            return String(data: Data(bytes[2...]), encoding: .utf16LittleEndian) ?? ""
        }
        if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
            return String(data: Data(bytes[2...]), encoding: .utf16BigEndian) ?? ""
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    // MARK: - Helpers

    // File name without folder and extension.
    private static func baseName(_ fileName: String) -> String {
        ((fileName as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isNewline }).map(String.init)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Rule 1: Spotify account data. nil when the text is not that.
    private static func readSpotifyJSON(_ text: String, fallbackName: String) -> [ImportedList]? {
        guard trimmed(text).hasPrefix("{"),
              let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let playlists = root["playlists"] as? [[String: Any]] else { return nil }
        return playlists.map { playlist -> ImportedList in
            var songs: [WantedSong] = []
            for item in (playlist["items"] as? [[String: Any]]) ?? [] {
                guard let track = item["track"] as? [String: Any],
                      let title = (track["trackName"] as? String).map(trimmed), !title.isEmpty else { continue }
                songs.append(WantedSong(title: title,
                                        artist: trimmed(track["artistName"] as? String ?? ""),
                                        album: trimmed(track["albumName"] as? String ?? "")))
            }
            return ImportedList(name: (playlist["name"] as? String) ?? fallbackName, songs: songs)
        }
    }

    // Rule 2: Apple Music / iTunes plist. nil when the text is not that.
    private static func readAppleXML(_ text: String, fallbackName: String) -> [ImportedList]? {
        guard text.contains("<plist"),
              let root = (try? PropertyListSerialization.propertyList(from: Data(text.utf8), options: [], format: nil))
                  as? [String: Any],
              let tracks = root["Tracks"] as? [String: Any] else { return nil }
        func song(_ info: [String: Any]) -> WantedSong? {
            guard let title = (info["Name"] as? String).map(trimmed), !title.isEmpty else { return nil }
            var seconds: Double?
            if let ms = (info["Total Time"] as? NSNumber)?.doubleValue, ms > 0 { seconds = ms / 1000 }
            return WantedSong(title: title, artist: trimmed(info["Artist"] as? String ?? ""),
                              album: trimmed(info["Album"] as? String ?? ""), seconds: seconds)
        }
        var lists: [ImportedList] = []
        for playlist in (root["Playlists"] as? [[String: Any]]) ?? [] {
            if playlist["Master"] != nil || playlist["Distinguished Kind"] != nil { continue }
            var songs: [WantedSong] = []
            for item in (playlist["Playlist Items"] as? [[String: Any]]) ?? [] {
                guard let id = (item["Track ID"] as? NSNumber)?.intValue,
                      let info = tracks[String(id)] as? [String: Any], let wanted = song(info) else { continue }
                songs.append(wanted)
            }
            lists.append(ImportedList(name: (playlist["Name"] as? String) ?? fallbackName, songs: songs))
        }
        if lists.contains(where: { !$0.songs.isEmpty }) { return lists }
        // No usable playlists: one list of all tracks, in track id order.
        let ids = tracks.keys.sorted { (Int($0) ?? Int.max, $0) < (Int($1) ?? Int.max, $1) }
        let all = ids.compactMap { (tracks[$0] as? [String: Any]).flatMap(song) }
        return [ImportedList(name: fallbackName, songs: all)]
    }

    // Rules 3 to 5 on text. `ext` is the file extension ("" for pasted text).
    private static func readText(_ text: String, name: String, ext: String) throws -> [ImportedList] {
        if ext == "m3u" || ext == "m3u8" || trimmed(text).hasPrefix("#EXTM3U") {
            return [ImportedList(name: name, songs: readM3U(text))]
        }
        if let first = lines(text).first(where: { !trimmed($0).isEmpty }) {
            let separator: Character = first.contains("\t") ? "\t" : ","
            let headings = splitRow(first, separator).map(heading)
            let titleAt = column(headings, titleHeadings)
            if titleAt == nil, headings.contains("video id") { throw PlaylistImportError.youTubeIdsOnly }
            if let titleAt, let artistAt = column(headings, artistHeadings) {
                return readTable(text, name: name, separator: separator, headings: headings,
                                 titleAt: titleAt, artistAt: artistAt)
            }
        }
        return [ImportedList(name: name, songs: readPlainLines(text))]
    }

    private static let titleHeadings = ["track name", "title", "song", "song name", "name", "track", "song title"]
    private static let artistHeadings = ["artist name(s)", "artist name", "artist", "artists", "artist(s)", "artist name 1"]
    private static let albumHeadings = ["album name", "album", "album title"]
    private static let lengthHeadings = ["track duration (ms)", "duration (ms)", "duration_ms", "duration", "length", "time"]
    private static let playlistHeadings = ["playlist name", "playlist"]

    private static func heading(_ cell: String) -> String {
        trimmed(cell).trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased()
    }

    // The first of `names` (in that order) that is a heading.
    private static func column(_ headings: [String], _ names: [String]) -> Int? {
        for name in names {
            if let at = headings.firstIndex(of: name) { return at }
        }
        return nil
    }

    // One table line as cells (tab: plain split; comma: CSV quotes).
    private static func splitRow(_ line: String, _ separator: Character) -> [String] {
        if separator == "\t" { return line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        return CSVTable.parse(line).first ?? []
    }

    // Rule 4 body.
    private static func readTable(_ text: String, name: String, separator: Character, headings: [String],
                                  titleAt: Int, artistAt: Int) -> [ImportedList] {
        let rows: [[String]]
        if separator == "\t" {
            rows = lines(text).filter { !trimmed($0).isEmpty }.map { splitRow($0, "\t") }
        } else {
            rows = CSVTable.parse(text)
        }
        let albumAt = column(headings, albumHeadings)
        let lengthAt = column(headings, lengthHeadings)
        let playlistAt = column(headings, playlistHeadings)
        let headingSaysMs = lengthAt.map { headings[$0].contains("ms") } ?? false
        func cell(_ row: [String], _ at: Int?) -> String {
            guard let at, at < row.count else { return "" }
            return trimmed(row[at])
        }
        var lists: [ImportedList] = []
        var listAt: [String: Int] = [:]
        for row in rows.dropFirst() {
            let title = cell(row, titleAt)
            if title.isEmpty { continue }
            let seconds = lengthAt == nil ? nil : ImportText.seconds(cell(row, lengthAt), headingSaysMs: headingSaysMs)
            let song = WantedSong(title: title, artist: cell(row, artistAt), album: cell(row, albumAt), seconds: seconds)
            var listName = cell(row, playlistAt)
            if listName.isEmpty { listName = name }
            if let at = listAt[listName] {
                lists[at].songs.append(song)
            } else {
                listAt[listName] = lists.count
                lists.append(ImportedList(name: listName, songs: [song]))
            }
        }
        return lists
    }

    // Rule 3 body.
    private static func readM3U(_ text: String) -> [WantedSong] {
        var songs: [WantedSong] = []
        var pending: (seconds: Double?, said: String)?
        for raw in lines(text) {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF:") {
                let info = String(line.dropFirst("#EXTINF:".count))
                var lengthText = ""
                var said = info
                if let comma = info.firstIndex(of: ",") {
                    lengthText = String(info[..<comma])
                    said = String(info[info.index(after: comma)...])
                }
                let seconds = lengthText.split(whereSeparator: { $0.isWhitespace }).first.flatMap { Double($0) }
                pending = (seconds.flatMap { $0 > 0 ? $0 : nil }, said)
                continue
            }
            if line.hasPrefix("#") { continue }
            var said = ""
            var seconds: Double?
            if let info = pending { said = info.said; seconds = info.seconds }
            pending = nil
            if trimmed(said).isEmpty {
                // No name: the file name without folder and extension.
                let file = line.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? line
                said = (file as NSString).deletingPathExtension
            }
            var artist = ""
            var title = trimmed(said)
            if let parts = ImportText.splitLine(said) { artist = parts.artist; title = parts.title }
            if title.isEmpty { continue }
            songs.append(WantedSong(title: title, artist: artist, seconds: seconds, path: line))
        }
        return songs
    }

    // Rule 5 body.
    private static func readPlainLines(_ text: String) -> [WantedSong] {
        lines(text).compactMap { line in
            guard let parts = ImportText.splitLine(line), !parts.title.isEmpty else { return nil }
            return WantedSong(title: parts.title, artist: parts.artist)
        }
    }
}
