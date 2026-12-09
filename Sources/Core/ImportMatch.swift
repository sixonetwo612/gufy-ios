import Foundation

// Batch 9b (B1): finds library tracks for the songs a playlist file asks for. Pure.
// Desktop: secret_player/src/playlist_import.rs LibraryIndex::match_songs. Pinned in Tests/ImportMatchTests.swift.
// Also used by HistoryImport (B2) through `titleKeys` and `artistMatches`.
enum ImportMatch {
    /// A requested length more than this far from the track's length never matches.
    static let maxLengthGap = 25.0
    /// Codecs that earn the lossless bonus (Track.codec, lowercased).
    static let losslessCodecs: Set<String> = ["flac", "alac", "wav", "aiff", "pcm"]

    /// The compare key of a title: first line only; text in [..] and (..) dropped; a trailing " V2",
    /// " Version 3", " ver. 2" (any case, any number) dropped; case and accents folded; letters and digits only.
    /// "Slamm [V2]" -> "slamm", "Café (Live)" -> "cafe", "Up 2 Me" -> "up2me".
    static func titleKey(_ title: String) -> String {
        // First line only.
        var firstLine = Substring(title)
        if let end = title.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) { firstLine = title[..<end] }
        // Drop text inside [..] and (..), counting nesting.
        var kept: [Character] = []
        var depth = 0
        for ch in firstLine {
            if ch == "(" || ch == "[" { depth += 1 }
            else if ch == ")" || ch == "]" { if depth > 0 { depth -= 1 } }
            else if depth == 0 { kept.append(ch) }
        }
        let withoutVersion = dropTrailingVersion(kept)
        // Fold case and accents, keep letters and digits.
        let folded = String(withoutVersion).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    // Drops a trailing " V2", " Version 3" or " ver. 2" (needs something before it).
    private static func dropTrailingVersion(_ chars: [Character]) -> [Character] {
        var end = chars.count
        while end > 0, chars[end - 1].isWhitespace { end -= 1 }
        var i = end
        while i > 0, chars[i - 1].isASCII, chars[i - 1].isNumber { i -= 1 }
        if i == end { return Array(chars[..<end]) }
        var j = i
        while j > 0, chars[j - 1].isWhitespace { j -= 1 }
        var k = j
        while k > 0, chars[k - 1].isLetter || chars[k - 1] == "." { k -= 1 }
        let word = String(chars[k..<j]).lowercased()
        guard ["v", "ver", "ver.", "version"].contains(word), k > 0, chars[k - 1].isWhitespace else {
            return Array(chars[..<end])
        }
        var rest = k
        while rest > 0, chars[rest - 1].isWhitespace { rest -= 1 }
        return rest > 0 ? Array(chars[..<rest]) : Array(chars[..<end])
    }

    /// The keys a requested title may match: titleKey of the whole title, plus titleKey of the part before the
    /// first " - " when there is one and its key is not empty ("Slamm - 2023 Remaster" -> ["slamm2023remaster",
    /// "slamm"]). No repeats, whole title first.
    static func titleKeys(_ title: String) -> [String] {
        var keys = [titleKey(title)]
        if let range = title.range(of: " - ") {
            let shorter = titleKey(String(title[..<range.lowerBound]))
            if !shorter.isEmpty, !keys.contains(shorter) { keys.append(shorter) }
        }
        return keys
    }

    // A name folded for comparing.
    private static func foldName(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when `artist` is empty, or a name in ImportText.names(artist) equals (case and accent folded) a name
    /// in ImportText.names of the track's trackArtist or of its artist.
    static func artistMatches(_ track: Track, artist: String) -> Bool {
        if artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        let wanted = ImportText.names(artist).map(foldName)
        if wanted.isEmpty { return false }
        let have = Set((ImportText.names(track.trackArtist) + ImportText.names(track.artist)).map(foldName))
        return wanted.contains { have.contains($0) }
    }

    // "folder/file" tail of a path: "\" read as "/", lowercased, last two parts. `fileOnly` is the last part.
    private static func pathTails(_ path: String) -> (two: String?, fileOnly: String)? {
        let parts = path.replacingOccurrences(of: "\\", with: "/").lowercased()
            .split(separator: "/", omittingEmptySubsequences: true)
        guard let last = parts.last else { return nil }
        let two: String? = parts.count >= 2 ? "\(parts[parts.count - 2])/\(last)" : nil
        return (two, String(last))
    }

    /// Built once per import (20,000 tracks: tracks are grouped by titleKey up front, never scanned per song).
    struct Index {
        private let tracks: [Track]
        private let byKey: [String: [Int]]          // titleKey -> track positions, in order
        private let byTail: [String: Int]           // "folder/file" -> first track
        private let byFileName: [String: Int]       // "file" -> first track

        init(tracks: [Track]) {
            self.tracks = tracks
            var byKey: [String: [Int]] = [:]
            var byTail: [String: Int] = [:]
            var byFileName: [String: Int] = [:]
            for (position, track) in tracks.enumerated() {
                byKey[ImportMatch.titleKey(track.title), default: []].append(position)
                for path in [track.file ?? "", track.part] where !path.isEmpty {
                    guard let tails = ImportMatch.pathTails(path) else { continue }
                    if let two = tails.two, byTail[two] == nil { byTail[two] = position }
                    if byFileName[tails.fileOnly] == nil { byFileName[tails.fileOnly] = position }
                }
            }
            self.byKey = byKey
            self.byTail = byTail
            self.byFileName = byFileName
        }

        /// One answer per wanted song, in order (nil = not found). Rules, in order:
        ///  1. A song with a `path`: a track whose `file` (or `part`), with "\" read as "/" and lowercased, ends
        ///     with the path's last two components ("folder/file.ext", "\" read as "/", lowercased) wins.
        ///  2. Else candidates: tracks whose titleKey is one of titleKeys(song.title) and artistMatches(song.artist).
        ///  3. Score = 100 - |song.seconds - track length| (both known; over maxLengthGap = not a candidate),
        ///     +5 same album (titleKey of album names equal, song album not empty), +2 lossless codec.
        ///     Highest score wins; a tie keeps the track that came first in `tracks`.
        func match(_ songs: [WantedSong]) -> [Track?] {
            songs.map { matchOne($0) }
        }

        private func matchOne(_ song: WantedSong) -> Track? {
            if !song.path.isEmpty, let tails = ImportMatch.pathTails(song.path) {
                let hit = tails.two.map { byTail[$0] } ?? byFileName[tails.fileOnly]
                if let hit { return tracks[hit] }
            }
            let albumKey = song.album.isEmpty ? "" : ImportMatch.titleKey(song.album)
            var best: (score: Double, position: Int)?
            for key in ImportMatch.titleKeys(song.title) where !key.isEmpty {   // an empty key matches nothing
                for position in byKey[key] ?? [] {
                    let track = tracks[position]
                    var score = 100.0
                    if let wanted = song.seconds, let ms = track.durationMs {
                        let gap = abs(wanted - Double(ms) / 1000)
                        if gap > ImportMatch.maxLengthGap { continue }
                        score -= gap
                    }
                    if let current = best, score + 7 < current.score { continue }  // cannot win: skip the slow checks
                    if !ImportMatch.artistMatches(track, artist: song.artist) { continue }
                    if !albumKey.isEmpty, ImportMatch.titleKey(track.album) == albumKey { score += 5 }
                    if ImportMatch.losslessCodecs.contains(track.codec.lowercased()) { score += 2 }
                    if let current = best {
                        if score > current.score || (score == current.score && position < current.position) {
                            best = (score, position)
                        }
                    } else {
                        best = (score, position)
                    }
                }
            }
            return best.map { tracks[$0.position] }
        }
    }
}
