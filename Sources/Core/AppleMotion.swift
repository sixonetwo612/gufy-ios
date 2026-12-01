import Foundation

// Pure helpers for finding an album's Apple Music "motion cover" (the moving artwork).
// Ported from secret_player/src/apple_motion.rs. Nothing here touches the network or the disk,
// so all of it is unit tested with small fake pages and playlists.
//
// How it works: an album's page on music.apple.com carries the address of a looping video
// (an HLS playlist, .m3u8) for the tall (3:4) and square (1:1) covers. The playlist lists several
// sizes; we pick one, read its list of pieces, and a different type downloads and joins them.

// The two shapes of motion cover the lock screen can show.
enum MotionKind: String, CaseIterable {
    case tall = "tall"       // 3:4, the full-screen lock screen
    case square = "square"   // 1:1, the small cover
}

// One way a video is offered: its address, shorter side in pixels, bits a second, and whether it is H.264.
struct HLSVariant: Equatable {
    var url: String
    var side: Int
    var bandwidth: Int
    var h264: Bool
}

// The pieces of one video: an optional opening piece (fMP4 "init") and the pieces in order.
struct HLSPieces: Equatable {
    var opening: String?
    var parts: [String]
}

enum AppleMotion {
    // MARK: names

    // A name as two names are compared: no accents, no case, no brackets (features, editions),
    // no " - Single" or " - EP", only letters and digits.
    static func plainName(_ name: String) -> String {
        let first = name.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let folded = first.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var kept = ""
        var depth = 0
        for letter in folded {
            if letter == "(" || letter == "[" || letter == "{" {
                depth += 1
            } else if letter == ")" || letter == "]" || letter == "}" {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                kept.append(letter)
            }
        }
        var trimmed = kept.trimmingCharacters(in: .whitespaces)
        for suffix in [" - single", " - ep"] where trimmed.hasSuffix(suffix) {
            trimmed = String(trimmed.dropLast(suffix.count))
        }
        return String(trimmed.filter { $0.isLetter || $0.isNumber })
    }

    // Whether Apple's album name is ours: the same once both are plain, and something left to compare.
    static func sameName(_ ours: String, _ theirs: String) -> Bool {
        let a = plainName(ours)
        return !a.isEmpty && a == plainName(theirs)
    }

    // Whether Apple's artist is ours: our first credited artist is part of Apple's credit, or the other way round.
    static func sameArtist(_ ours: String, _ theirs: String) -> Bool {
        var lead = ours.split(whereSeparator: { ",&;".contains($0) }).first.map(String.init) ?? ""
        if let at = lead.range(of: " feat") { lead = String(lead[..<at.lowerBound]) }
        if let at = lead.range(of: " x ") { lead = String(lead[..<at.lowerBound]) }
        let a = plainName(lead)
        let b = plainName(theirs)
        return !a.isEmpty && !b.isEmpty && (b.contains(a) || a.contains(b))
    }

    // MARK: finding the album page

    // From the store's public search answer (JSON): up to `limit` pages of results that are this album by
    // this artist (no query part, no duplicates). Results whose store name equals ours (ignoring case and
    // accents) come first, then the others that only match once brackets are dropped; each group keeps
    // the store's order. Empty when the store does not list that album.
    static func pickAlbums(searchJSON: Data, artist: String, album: String, limit: Int = 3) -> [String] {
        guard !plainName(album).isEmpty,
              let root = try? JSONSerialization.jsonObject(with: searchJSON) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        let options: String.CompareOptions = [.diacriticInsensitive, .caseInsensitive]
        let ours = album.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: options, locale: nil)
        var exact: [String] = []
        var loose: [String] = []
        for result in results {
            let theirArtist = result["artistName"] as? String ?? ""
            let theirAlbum = result["collectionName"] as? String ?? ""
            guard sameArtist(artist, theirArtist), sameName(album, theirAlbum),
                  let link = result["collectionViewUrl"] as? String else { continue }
            let clean = link.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? link
            guard isAlbumLink(clean), !exact.contains(clean), !loose.contains(clean) else { continue }
            let theirs = theirAlbum.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: options, locale: nil)
            if theirs == ours { exact.append(clean) } else { loose.append(clean) }
        }
        return Array((exact + loose).prefix(limit))
    }

    // The first of `pickAlbums` (kept for callers that want just one).
    static func pickAlbum(searchJSON: Data, artist: String, album: String) -> String? {
        return pickAlbums(searchJSON: searchJSON, artist: artist, album: album).first
    }

    // Whether a link is to an album on Apple Music.
    static func isAlbumLink(_ link: String) -> Bool {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("https://music.apple.com/") else { return false }
        let rest = text.dropFirst("https://music.apple.com/".count)
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count > 2 && parts[1] == "album" && !parts[2].isEmpty
    }

    // Whether an address is one Apple serves pages or video from, over HTTPS. Only these are ever asked for.
    static func isApple(_ link: String) -> Bool {
        guard link.hasPrefix("https://") else { return false }
        let rest = link.dropFirst("https://".count)
        let host = rest.split(whereSeparator: { "/?#".contains($0) }).first.map { String($0).lowercased() } ?? ""
        return host == "music.apple.com" || host.hasSuffix(".apple.com") || host.hasSuffix(".mzstatic.com")
    }

    // MARK: reading the page

    private static func pageKeys(_ kind: MotionKind) -> [String] {
        switch kind {
        case .tall: return ["\"motionDetailTall\"", "\"motionTallVideo3x4\""]
        case .square: return ["\"motionDetailSquare\"", "\"motionSquareVideo1x1\"", "\"motionArtworkSquare\""]
        }
    }

    // The address of a motion cover's video (an .m3u8) in an album page's HTML. nil if the album has none of that kind.
    static func videoURL(inPage html: String, kind: MotionKind) -> String? {
        for key in pageKeys(kind) {
            guard let found = html.range(of: key) else { continue }
            var after = String(html[found.upperBound...].prefix(4000))
            // The entry must be an object ("key":{...}), not "key":null, or we would read the next entry's video.
            let trimmed = after.drop(while: { $0 == ":" || $0 == " " || $0 == "\n" })
            guard trimmed.first == "{" else { continue }
            // Stop at the next cover entry so we never read another cover's video.
            if let next = trimmed.dropFirst().range(of: "\"motion") {
                after = String(trimmed[..<next.lowerBound])
            } else {
                after = String(trimmed)
            }
            let marker = "\"video\":\""
            guard let start = after.range(of: marker) else { continue }
            let tail = after[start.upperBound...]
            guard let end = tail.firstIndex(of: "\"") else { continue }
            let url = String(tail[..<end])
                .replacingOccurrences(of: "\\u002F", with: "/")
                .replacingOccurrences(of: "\\/", with: "/")
            if url.hasPrefix("https://") && url.contains(".m3u8") { return url }
        }
        return nil
    }

    // MARK: playlists

    // The attributes of one playlist line, e.g. `BANDWIDTH=123,CODECS="avc1.64001f"`. Quoted values may hold commas.
    static func attributes(_ list: String) -> [String: String] {
        var result: [String: String] = [:]
        var key = ""
        var value = ""
        var inKey = true
        var quoted = false
        for letter in list {
            if inKey {
                if letter == "=" {
                    inKey = false
                } else if letter == "," {
                    key = ""
                } else {
                    key.append(letter)
                }
            } else if letter == "\"" {
                quoted.toggle()
            } else if letter == "," && !quoted {
                result[key.trimmingCharacters(in: .whitespaces)] = value.trimmingCharacters(in: .whitespaces)
                key = ""
                value = ""
                inKey = true
            } else {
                value.append(letter)
            }
        }
        if !inKey { result[key.trimmingCharacters(in: .whitespaces)] = value.trimmingCharacters(in: .whitespaces) }
        return result
    }

    // An address as written in a playlist, made whole against the playlist's own address.
    static func resolve(base: String, _ uri: String) -> String {
        if uri.hasPrefix("https://") || uri.hasPrefix("http://") { return uri }
        guard let baseURL = URL(string: base), let whole = URL(string: uri, relativeTo: baseURL) else { return uri }
        return whole.absoluteURL.absoluteString
    }

    // The videos a master playlist offers. Key-frame-only (trick play) streams are not videos to play.
    static func variants(master: String, base: String) -> [HLSVariant] {
        var found: [HLSVariant] = []
        let lines = master.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            let prefix = "#EXT-X-STREAM-INF:"
            guard line.hasPrefix(prefix) else { continue }
            let attrs = attributes(String(line.dropFirst(prefix.count)))
            // The address is the next line that is not empty and not a tag.
            var uri: String?
            while index < lines.count {
                let next = lines[index]
                index += 1
                if !next.isEmpty && !next.hasPrefix("#") { uri = next; break }
            }
            guard let address = uri else { break }
            var side = 0
            if let size = attrs["RESOLUTION"] {
                let parts = size.split(separator: "x")
                if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) { side = min(w, h) }
            }
            let bandwidth = Int(attrs["AVERAGE-BANDWIDTH"] ?? attrs["BANDWIDTH"] ?? "") ?? 0
            let h264 = (attrs["CODECS"] ?? "").hasPrefix("avc1")
            found.append(HLSVariant(url: resolve(base: base, address), side: side, bandwidth: bandwidth, h264: h264))
        }
        return found
    }

    // Which video to fetch: H.264 (every iPhone plays it), the smallest that is still `side` pixels
    // across (else the biggest there is), and of those the best quality.
    static func choose(_ variants: [HLSVariant], side: Int) -> HLSVariant? {
        let good = variants.filter { $0.h264 && $0.side > 0 }
        let big = good.filter { $0.side >= side }.map { $0.side }.min() ?? good.map { $0.side }.max()
        guard let wanted = big else { return nil }
        return good.filter { $0.side == wanted }.max(by: { $0.bandwidth < $1.bandwidth })
    }

    // A video's own playlist: its opening piece (fMP4 "init", if it has one) and its pieces in order.
    static func pieces(media: String, base: String) -> HLSPieces {
        var opening: String?
        var parts: [String] = []
        for raw in media.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-MAP:") {
                if let uri = attributes(String(line.dropFirst("#EXT-X-MAP:".count)))["URI"] {
                    opening = resolve(base: base, uri)
                }
            } else if !line.hasPrefix("#") {
                parts.append(resolve(base: base, line))
            }
        }
        return HLSPieces(opening: opening, parts: parts)
    }

    // The addresses to download, in order, each once. A video kept as ONE file is listed as byte ranges of it,
    // all with the same address: that file is fetched once, whole, and is already in the right order.
    static func downloadList(_ pieces: HLSPieces) -> [String] {
        var list: [String] = []
        for url in (pieces.opening.map { [$0] } ?? []) + pieces.parts where !list.contains(url) {
            list.append(url)
        }
        return list
    }

    // Whether the playlist says its pieces are encrypted (we cannot join those).
    static func isEncrypted(media: String) -> Bool {
        for raw in media.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-KEY:") && attributes(String(line.dropFirst("#EXT-X-KEY:".count)))["METHOD"] != "NONE" {
                return true
            }
        }
        return false
    }

    // Whether the pieces are MPEG-TS (we only join fMP4 into .mp4).
    static func isFragmentedMP4(_ pieces: HLSPieces) -> Bool {
        if pieces.opening != nil { return true }
        guard let first = pieces.parts.first else { return false }
        let path = first.split(separator: "?").first.map(String.init) ?? first
        return path.hasSuffix(".mp4") || path.hasSuffix(".m4s") || path.hasSuffix(".m4v")
    }
}
