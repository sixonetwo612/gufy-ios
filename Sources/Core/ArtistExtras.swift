import Foundation

// Batch 9a (B4): the pure parts of the artist page extras: reading what the Gufy server and Deezer say, and
// working out the "Fans also like" cards. No network and no screen here, so it is all unit tested
// (Tests/ArtistExtrasTests.swift).

// An artist the people on the Gufy server play, and how many of them.
struct ServerArtist: Equatable, Hashable {
    let name: String
    let listeners: Int
}

// An artist as Deezer describes them (the one searched for, or one related to it).
struct DeezerArtist: Codable, Equatable, Hashable {
    let id: Int
    let name: String
    let fans: Int
    let link: String         // Deezer's page for the artist ("" when it gave none)
    let picture: String?     // the medium picture's address (only Deezer's own picture store)
}

// One card on the "Fans also like" shelf.
struct AlsoLikeCard: Identifiable, Equatable {
    var id: String { key }
    let key: String            // the name, folded: stable id and the way duplicates are spotted
    let name: String
    let under: String          // the small line under the name
    let inLibrary: Bool        // true: opens their page in the app
    let picture: String?       // a Deezer picture address, for artists not in the library
    let link: URL?             // where a card of an artist not in the library opens (Deezer)
}

enum ArtistExtras {
    // The most cards on the shelf (as on the desktop).
    static let shelfMost = 16
    // What Deezer said is good for a week.
    static let freshSeconds: Double = 7 * 24 * 3600
    // The largest picture taken, in bytes.
    static let pictureMost = 1024 * 1024

    // A name for comparing: trimmed, lower case, no accents. "  Beyoncé " -> "beyonce".
    static func key(_ name: String) -> String {
        LibraryIndex.fold(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // Whether Deezer's answer saved at `savedAt` is still good at `now` (a clock that went back counts as stale).
    static func isFresh(savedAt: Double, now: Double) -> Bool {
        now >= savedAt && now - savedAt < freshSeconds
    }

    // Only Deezer's own picture store (https, dzcdn.net or a sub-domain of it) is ever fetched for pictures.
    static func isDeezerPicture(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "dzcdn.net" || host.hasSuffix(".dzcdn.net")
    }

    // Only a deezer.com page is ever opened from a card.
    static func isDeezerPage(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "deezer.com" || host.hasSuffix(".deezer.com")
    }

    // JPEG or PNG bytes of a sensible size (not a web page, not huge).
    static func looksLikePicture(_ data: Data) -> Bool {
        guard data.count > 8, data.count <= pictureMost else { return false }
        let head = [UInt8](data.prefix(4))
        return head.starts(with: [0xFF, 0xD8]) || head == [0x89, 0x50, 0x4E, 0x47]
    }

    // MARK: reading answers

    // The server's {"artists":[{"name":..,"listeners":..}]} (a bare list is taken too). Bad answer -> [].
    static func serverArtists(from data: Data) -> [ServerArtist] {
        let root = try? JSONSerialization.jsonObject(with: data)
        let list: [Any]
        if let object = root as? [String: Any], let found = object["artists"] as? [Any] {
            list = found
        } else if let found = root as? [Any] {
            list = found
        } else {
            return []
        }
        return list.compactMap { item in
            guard let row = item as? [String: Any], let name = row["name"] as? String, !name.isEmpty else { return nil }
            return ServerArtist(name: name, listeners: (row["listeners"] as? Int) ?? 0)
        }
    }

    // One artist object of Deezer's JSON.
    private static func deezerArtist(_ row: [String: Any]) -> DeezerArtist? {
        guard let id = row["id"] as? Int, let name = row["name"] as? String, !name.isEmpty else { return nil }
        let picture = (row["picture_medium"] as? String).flatMap { isDeezerPicture($0) ? $0 : nil }
        var link = (row["link"] as? String) ?? ""
        if !isDeezerPage(link) { link = "" }
        return DeezerArtist(id: id, name: name, fans: (row["nb_fan"] as? Int) ?? 0, link: link, picture: picture)
    }

    // The answer of /search/artist: the artist whose name matches `name` (ignoring case and accents), the first
    // one when several do. No match -> nil (a near name is never taken for the artist).
    static func bestMatch(searchJSON: Data, name: String) -> DeezerArtist? {
        guard let root = (try? JSONSerialization.jsonObject(with: searchJSON)) as? [String: Any],
              let rows = root["data"] as? [Any] else { return nil }
        let wanted = key(name)
        for item in rows {
            if let row = item as? [String: Any], let artist = deezerArtist(row), key(artist.name) == wanted {
                return artist
            }
        }
        return nil
    }

    // The answer of /artist/<id>/related: at most `limit` artists, in Deezer's order.
    static func related(json: Data, limit: Int = shelfMost) -> [DeezerArtist] {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let rows = root["data"] as? [Any] else { return [] }
        let found = rows.compactMap { ($0 as? [String: Any]).flatMap(deezerArtist) }
        return Array(found.prefix(limit))
    }

    // Deezer's page for an artist: their own link, else the page for their id.
    static func pageURL(_ artist: DeezerArtist) -> URL? {
        if !artist.link.isEmpty, let url = URL(string: artist.link) { return url }
        return URL(string: "https://www.deezer.com/artist/\(artist.id)")
    }

    // Deezer's search page for a name (for a card of an artist Deezer did not list as related).
    static func searchURL(_ name: String) -> URL? {
        URL(string: "https://www.deezer.com/search/" + GufyServerClient.percentEncoded(name))
    }

    // MARK: the shelf

    // The cards: the server's artists first, then Deezer's; each artist once (ignoring case and accents), never the
    // artist the page is about, at most `limit`. `libraryKeys` holds the folded names of the artists in the library.
    static func cards(server: [ServerArtist], deezer: [DeezerArtist], selfName: String,
                      libraryKeys: Set<String>, limit: Int = shelfMost) -> [AlsoLikeCard] {
        var seen: Set<String> = [key(selfName)]
        var out: [AlsoLikeCard] = []
        func deezerNamed(_ k: String) -> DeezerArtist? { deezer.first { key($0.name) == k } }
        for artist in server {
            let k = key(artist.name)
            guard !k.isEmpty, seen.insert(k).inserted else { continue }
            let other = deezerNamed(k)
            let n = artist.listeners
            out.append(AlsoLikeCard(
                key: k, name: artist.name,
                under: "\(n) listener\(n == 1 ? "" : "s") on your server",
                inLibrary: libraryKeys.contains(k),
                picture: other?.picture,
                link: other.flatMap(pageURL) ?? searchURL(artist.name)))
        }
        for artist in deezer {
            let k = key(artist.name)
            guard !k.isEmpty, seen.insert(k).inserted else { continue }
            let known = libraryKeys.contains(k)
            out.append(AlsoLikeCard(
                key: k, name: artist.name,
                under: known ? "In your library" : "\(FanCount.short(artist.fans)) fans on Deezer",
                inLibrary: known, picture: artist.picture, link: pageURL(artist)))
        }
        return Array(out.prefix(limit))
    }
}

// What Deezer said about one artist, as kept on disk for a week.
struct DeezerExtras: Codable, Equatable {
    var savedAt: Double
    var artist: DeezerArtist?        // nil: Deezer has no artist of that name
    var related: [DeezerArtist]
}

// Made-up answers for the demo (-FakePlex), so the UI tests never use the network.
enum ArtistExtrasFake {
    // Aurora Vale is a library artist; Mika Sorensen too; "Neon Parade" is not.
    static let fans = 1_234_567
    static let server = [ServerArtist(name: "Mika Sorensen", listeners: 3),
                         ServerArtist(name: "Neon Parade", listeners: 2)]
    static let deezer = [DeezerArtist(id: 900_001, name: "Aurora Vale", fans: fans, link: "", picture: nil),
                         DeezerArtist(id: 900_002, name: "Glass Harbor", fans: 48_000, link: "", picture: nil)]
    // The one library song that is "hot": the first song of the first fake album (key 1001).
    static let hot = [HotSong(rank: 1, title: "Static Hearts", artist: "Aurora Vale", plays: 42, listeners: 3)]
}
