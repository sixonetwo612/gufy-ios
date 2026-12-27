import Foundation

// Reads Plex's JSON replies (ported from secret_player's plex.rs).
// Plex's JSON is loose, so it is read as plain dictionaries and arrays,
// and missing fields simply become empty values.
enum PlexParse {
    typealias JSON = [String: Any]

    // Turns reply bytes into JSON. Titles can hold bytes that are not
    // UTF-8 (old Windows-1252 text); those are replaced instead of failing.
    static func object(from data: Data) throws -> Any {
        if let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return value
        }
        let repaired = Data(String(decoding: data, as: UTF8.self).utf8)
        return try JSONSerialization.jsonObject(with: repaired, options: [.fragmentsAllowed])
    }

    // MARK: small readers

    static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }

    static func bool(_ value: Any?) -> Bool? {
        return value as? Bool
    }

    static func text(_ value: Any?) -> String {
        return (value as? String) ?? ""
    }

    // The first dictionary in a JSON array, or an empty one.
    static func first(_ value: Any?) -> JSON {
        guard let list = value as? [Any], let item = list.first as? JSON else { return [:] }
        return item
    }

    static func container(_ json: Any) -> JSON {
        return ((json as? JSON)?["MediaContainer"] as? JSON) ?? [:]
    }

    static func metadata(_ json: Any) -> [Any] {
        return (container(json)["Metadata"] as? [Any]) ?? []
    }

    // MARK: sign-in

    // The reply to "start a PIN": its id and code.
    static func pin(_ json: Any) -> PlexPin? {
        guard let object = json as? JSON,
              let id = int(object["id"]),
              let code = object["code"] as? String else { return nil }
        return PlexPin(id: id, code: code)
    }

    // The account token once the PIN is approved, nil while still waiting.
    static func authToken(_ json: Any) -> String? {
        guard let token = (json as? JSON)?["authToken"] as? String, !token.isEmpty else { return nil }
        return token
    }

    // MARK: servers

    // The server a plex.tv resource describes, if it is one. On the server's own
    // network (publicAddressMatches) its local addresses come first; from anywhere
    // else its public one does. The relay is always last.
    static func listedServer(_ resource: Any, accountToken: String) -> ListedServer? {
        guard let object = resource as? JSON else { return nil }
        let provides = text(object["provides"])
        let isServer = provides.split(separator: ",").contains {
            $0.trimmingCharacters(in: .whitespaces) == "server"
        }
        if !isServer { return nil }

        let sameNetwork = bool(object["publicAddressMatches"]) ?? true
        var rows: [(rank: Int, index: Int, uri: String, local: Bool)] = []
        let connections = (object["connections"] as? [Any]) ?? []
        for (index, item) in connections.enumerated() {
            guard let connection = item as? JSON, var uri = connection["uri"] as? String else { continue }
            while uri.hasSuffix("/") { uri.removeLast() }
            let relay = bool(connection["relay"]) ?? false
            let local = bool(connection["local"]) ?? false
            let rank: Int
            if relay {
                rank = 2
            } else if local == sameNetwork {
                rank = 0
            } else {
                rank = 1
            }
            rows.append((rank: rank, index: index, uri: uri, local: local && !relay))
        }
        rows.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.index < b.index
        }
        let name = (object["name"] as? String) ?? "Plex server"
        let token = (object["accessToken"] as? String) ?? accountToken
        return ListedServer(
            name: name,
            token: token,
            machine: object["clientIdentifier"] as? String,
            connections: rows.map { $0.uri },
            local: rows.map { $0.local }
        )
    }

    // The id a server answers "/identity" with.
    static func machineIdentifier(_ json: Any) -> String? {
        return container(json)["machineIdentifier"] as? String
    }

    // MARK: library

    // Keys of the music libraries ("artist" sections).
    static func musicSections(_ json: Any) -> [String] {
        let directories = (container(json)["Directory"] as? [Any]) ?? []
        return directories.compactMap { item in
            guard let section = item as? JSON, section["type"] as? String == "artist" else { return nil }
            return section["key"] as? String
        }
    }

    // One page of tracks: the songs, how many items the page held, and the total.
    static func tracksPage(_ json: Any) -> (tracks: [Track], count: Int, total: Int) {
        let items = metadata(json)
        let total = int(container(json)["totalSize"]) ?? 0
        return (items.compactMap(track), items.count, total)
    }

    // Playlists as (key, title) pairs.
    static func playlistList(_ json: Any) -> [(key: String, title: String)] {
        return metadata(json).compactMap { item in
            guard let object = item as? JSON,
                  let key = object["ratingKey"] as? String,
                  let title = object["title"] as? String else { return nil }
            return (key: key, title: title)
        }
    }

    // The songs of one playlist, in order.
    static func playlistItems(_ json: Any) -> [Track] {
        return metadata(json).compactMap(track)
    }

    // The songs of one playlist with Plex's id for each entry ("playlistItemID"), in order.
    static func playlistEntries(_ json: Any) -> (tracks: [Track], itemIDs: [String]) {
        var tracks: [Track] = []
        var ids: [String] = []
        for item in metadata(json) {
            guard let song = track(item) else { continue }
            let object = item as? JSON
            let raw = object?["playlistItemID"]
            let id = (raw as? String) ?? int(raw).map(String.init) ?? ""
            tracks.append(song)
            ids.append(id)
        }
        return (tracks, ids)
    }

    // The cover path from a song's own metadata page (album, own, then artist picture).
    static func coverThumb(_ json: Any) -> String? {
        let item = (metadata(json).first as? JSON) ?? [:]
        return (item["parentThumb"] as? String)
            ?? (item["thumb"] as? String)
            ?? (item["grandparentThumb"] as? String)
    }

    // Genre tags joined by "; ", blanks dropped.
    static func genres(_ item: JSON) -> String {
        let tags = (item["Genre"] as? [Any]) ?? []
        return tags.compactMap { ($0 as? JSON)?["tag"] as? String }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")
    }

    // One song from Plex JSON; nil when it has no key, title or file.
    static func track(_ value: Any) -> Track? {
        guard let item = value as? JSON,
              let key = item["ratingKey"] as? String,
              let title = item["title"] as? String else { return nil }
        let media = first(item["Media"])
        let part = first(media["Part"])
        let stream = first(part["Stream"])
        guard let partKey = part["key"] as? String else { return nil }

        // The song's year, else its album's; nonsense years are dropped.
        var year = int(item["year"]) ?? int(item["parentYear"])
        if let found = year, !(1900...2200).contains(found) { year = nil }

        return Track(
            key: key,
            title: title,
            artist: text(item["grandparentTitle"]),
            trackArtist: text(item["originalTitle"]),
            album: text(item["parentTitle"]),
            albumKey: text(item["parentRatingKey"]),
            number: int(item["index"]),
            disc: int(item["parentIndex"]),
            durationMs: int(item["duration"]),
            part: partKey,
            container: text(media["container"]),
            codec: text(media["audioCodec"]),
            bitrate: int(media["bitrate"]),
            bitDepth: int(stream["bitDepth"]),
            samplingRate: int(stream["samplingRate"]),
            thumb: (item["parentThumb"] as? String) ?? (item["thumb"] as? String),
            year: year,
            addedAt: int(item["addedAt"]) ?? 0,
            genre: genres(item),
            viewCount: int(item["viewCount"]),
            lastViewedAt: int(item["lastViewedAt"]),
            userRating: double(item["userRating"]),
            file: filePath(part)
        )
    }

    // The file path Plex gives a Part ("file"), or nil when it is missing or blank.
    static func filePath(_ part: JSON) -> String? {
        guard let path = part["file"] as? String, !path.isEmpty else { return nil }
        return path
    }

    // The file path of a song from its own metadata page, or nil.
    static func filePath(fromMetadata json: Any) -> String? {
        let item = (metadata(json).first as? JSON) ?? [:]
        return filePath(first(first(item["Media"])["Part"]))
    }
}
