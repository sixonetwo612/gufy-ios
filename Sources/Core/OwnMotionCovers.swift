import Foundation

// The user's OWN moving covers (animated cover files kept next to unreleased albums, turned into
// videos by their Gufy server). This file is the pure part: what the server's list looks like,
// how an album is matched to an entry, and which video wins. No network, no screen.

// What GET /api/covers/motion answers. Unknown fields are ignored; an entry with a bad id (or one
// that is missing fields) is dropped instead of spoiling the whole list.
struct OwnMotionIndex: Decodable, Equatable {
    struct Entry: Decodable, Equatable {
        let id: String
        let artist: String
        let album: String
        let square: Bool
        let tall: Bool
    }

    let version: Int
    let covers: [Entry]

    init(version: Int, covers: [Entry]) {
        self.version = version
        self.covers = covers
    }

    enum CodingKeys: String, CodingKey { case version, covers }

    // Reads one entry without failing the whole list when it is broken.
    private struct Maybe: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        version = try box.decode(Int.self, forKey: .version)
        let all = (try? box.decode([Maybe].self, forKey: .covers)) ?? []
        covers = all.compactMap { $0.entry }.filter { OwnMotionIndex.isValidID($0.id) }
    }

    // An id is exactly 16 lowercase hex characters (it ends up in a file name and a URL).
    static func isValidID(_ id: String) -> Bool {
        guard id.utf8.count == 16 else { return false }
        return id.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    // Makes names comparable: ignores capitals, accents and full-width letters, squeezes runs of
    // spaces into one and trims the ends. "Lyfë" -> "lyfe", "A  B\tC" -> "a b c".
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let parts = folded.split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: " ")
    }

    // The entry for an album. First artist AND album must both match; if nothing does, the album
    // name alone is enough, but only when exactly one entry has that album name.
    func match(artist: String?, album: String) -> Entry? {
        let wantedAlbum = OwnMotionIndex.normalize(album)
        guard !wantedAlbum.isEmpty else { return nil }
        let sameAlbum = covers.filter { OwnMotionIndex.normalize($0.album) == wantedAlbum }
        if let artist = artist {
            let wantedArtist = OwnMotionIndex.normalize(artist)
            if !wantedArtist.isEmpty,
               let both = sameAlbum.first(where: { OwnMotionIndex.normalize($0.artist) == wantedArtist }) {
                return both
            }
        }
        return sameAlbum.count == 1 ? sameAlbum[0] : nil
    }
}

// Which video a cover plays, as plain yes/no questions so every branch can be tested.
enum MotionSourcePick {
    enum Source: Equatable {
        case own          // the user's own cover from their server
        case apple        // Apple Music's
        case phoneMade    // a slow pan the phone makes from the still (lock screen, tall only)
        case none
    }

    // In the app: own square, then Apple square.
    static func inAppSquare(own: Bool, apple: Bool) -> Source {
        if own { return .own }
        return apple ? .apple : .none
    }

    // Lock screen, tall: Apple first, then own, then the phone-made pan (when it can make one).
    static func lockTall(apple: Bool, own: Bool, canMake: Bool) -> Source {
        if apple { return .apple }
        if own { return .own }
        return canMake ? .phoneMade : .none
    }

    // Lock screen, square: own, then Apple.
    static func lockSquare(own: Bool, apple: Bool) -> Source {
        return inAppSquare(own: own, apple: apple)
    }
}

// How often the list may be asked for again.
enum OwnMotionRefresh {
    static let minimumGap: TimeInterval = 6 * 3600

    static func isDue(last: Date?, now: Date) -> Bool {
        guard let last = last else { return true }
        return now.timeIntervalSince(last) >= minimumGap || now < last
    }
}
