import Foundation

/// The v1 art manifest served at GET /api/art/manifest (ART.md "Manifest").
/// Decoding is lenient: one bad album or asset is dropped, never the whole manifest (rule 2).
public struct ArtManifest: Codable, Equatable, Sendable {
    public static let supportedVersion = 1

    public var version: Int
    public var generated: String?
    public var albums: [ArtAlbum]

    public init(version: Int = 1, generated: String? = nil, albums: [ArtAlbum]) {
        self.version = version; self.generated = generated; self.albums = albums
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        generated = try? c.decodeIfPresent(String.self, forKey: .generated)
        albums = (try? c.decodeIfPresent(Lossy<ArtAlbum>.self, forKey: .albums))?.items ?? []
    }

    /// Matching rule: exact key in `keys` first, else the first entry whose `base` matches, else nil.
    public func entry(album: String, artist: String) -> ArtAlbum? {
        let key = ArtKey.key(album: album, artist: artist)
        if let hit = albums.first(where: { $0.keys.contains(key) }) { return hit }
        let base = ArtKey.base(album: album, artist: artist)
        return albums.first(where: { $0.base == base })
    }

    /// Every sha256 the manifest names (assets and their posters).
    public var allBlobs: Set<String> {
        var s = Set<String>()
        for a in albums { for asset in a.allAssets { s.insert(asset.sha256); if let p = asset.poster { s.insert(p) } } }
        return s
    }
}

public struct ArtAlbum: Codable, Equatable, Sendable {
    public var artist: String
    public var album: String
    public var keys: [String]
    public var base: String
    public var covers: [ArtAsset]
    public var altCovers: [ArtAsset]
    public var banner: ArtBanner?
    public var logo: ArtLogo?
    public var era: ArtEra?
    /// The era's piece of jewellery (pendant on its chain), transparent. Optional extension of the v1
    /// manifest (added 2026-12-18 for the Chain and Wheel looks); older manifests simply lack it.
    public var pendant: ArtAsset?
    /// More pieces of jewellery from the era, for the Chain album page's "Pieces from this era" strip.
    /// Optional extension of the v1 manifest (added 2026-12-20); older manifests simply lack it.
    public var pieces: [ArtPiece]

    enum CodingKeys: String, CodingKey {
        case artist, album, keys, base, covers, banner, logo, era, pendant, pieces
        case altCovers = "alt_covers"
    }

    public init(artist: String, album: String, keys: [String], base: String,
                covers: [ArtAsset] = [], altCovers: [ArtAsset] = [],
                banner: ArtBanner? = nil, logo: ArtLogo? = nil, era: ArtEra? = nil, pendant: ArtAsset? = nil,
                pieces: [ArtPiece] = []) {
        self.artist = artist; self.album = album; self.keys = keys; self.base = base
        self.covers = covers; self.altCovers = altCovers; self.banner = banner; self.logo = logo; self.era = era
        self.pendant = pendant; self.pieces = pieces
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artist = try c.decode(String.self, forKey: .artist)
        album = try c.decode(String.self, forKey: .album)
        keys = try c.decode([String].self, forKey: .keys)
        base = try c.decode(String.self, forKey: .base)
        covers = (try? c.decodeIfPresent(Lossy<ArtAsset>.self, forKey: .covers))?.items ?? []
        altCovers = (try? c.decodeIfPresent(Lossy<ArtAsset>.self, forKey: .altCovers))?.items ?? []
        banner = try? c.decodeIfPresent(ArtBanner.self, forKey: .banner)
        logo = try? c.decodeIfPresent(ArtLogo.self, forKey: .logo)
        era = try? c.decodeIfPresent(ArtEra.self, forKey: .era)
        pendant = try? c.decodeIfPresent(ArtAsset.self, forKey: .pendant)
        pieces = (try? c.decodeIfPresent(Lossy<ArtPiece>.self, forKey: .pieces))?.items ?? []
    }

    /// The pieces the strip shows: the main pendant first (under its own name when `pieces` lists it too, else
    /// no name), then the others in manifest order, each picture once (by sha256).
    /// Empty when there are fewer than two: one piece already hangs in the page's header.
    /// Examples: pendant P, pieces [Q, R] -> [P, Q, R]; pendant P, pieces ["Bell" P, Q] -> ["Bell" P, Q];
    /// pendant P alone -> []; no pendant, pieces [Q, R] -> [Q, R]; pieces [Q, Q] -> [].
    public var strip: [ArtPiece] {
        var all = pieces
        if let main = pendant {
            let named = pieces.first { $0.image.sha256 == main.sha256 }
            all = [named ?? ArtPiece(name: nil, image: main)] + pieces
        }
        var seen = Set<String>()
        let unique = all.filter { seen.insert($0.image.sha256).inserted }
        return unique.count >= 2 ? unique : []
    }

    var allAssets: [ArtAsset] {
        let single = [banner?.scene, banner?.art, logo?.still, logo?.motion, era?.image, pendant].compactMap { $0 }
        return covers + altCovers + single + pieces.map { $0.image }
    }
}

/// One named piece of jewellery from an era ("pieces" in the manifest). Dropped when its picture is bad.
public struct ArtPiece: Codable, Equatable, Sendable {
    /// "Bell chain, 2021"; nil when the owner gave no name.
    public var name: String?
    public var image: ArtAsset

    public init(name: String?, image: ArtAsset) { self.name = name; self.image = image }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        image = try c.decode(ArtAsset.self, forKey: .image)
    }
}

public struct ArtAsset: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case mp4, png, jpg }
    public enum Alpha: String, Codable, Sendable { case none, stacked }

    public var sha256: String
    public var type: Kind
    /// Shown size. For stacked alpha, h is the half height (the shown picture).
    public var w: Int
    public var h: Int
    public var alpha: Alpha
    public var frameMs: Int?
    public var bytes: Int?
    /// sha256 of a PNG first frame, for moving assets.
    public var poster: String?

    enum CodingKeys: String, CodingKey {
        case sha256, type, w, h, alpha, bytes, poster
        case frameMs = "frame_ms"
    }

    public init(sha256: String, type: Kind, w: Int, h: Int, alpha: Alpha = .none,
                frameMs: Int? = nil, bytes: Int? = nil, poster: String? = nil) {
        self.sha256 = sha256; self.type = type; self.w = w; self.h = h; self.alpha = alpha
        self.frameMs = frameMs; self.bytes = bytes; self.poster = poster
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sha256 = try c.decode(String.self, forKey: .sha256).lowercased()
        guard sha256.count == 64, sha256.allSatisfy({ $0.isHexDigit }) else {
            throw DecodingError.dataCorruptedError(forKey: .sha256, in: c, debugDescription: "not a sha256")
        }
        type = try c.decode(Kind.self, forKey: .type)
        w = try c.decode(Int.self, forKey: .w)
        h = try c.decode(Int.self, forKey: .h)
        guard w > 0, h > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .w, in: c, debugDescription: "empty size")
        }
        alpha = (try? c.decodeIfPresent(Alpha.self, forKey: .alpha)) ?? Alpha.none
        frameMs = try? c.decodeIfPresent(Int.self, forKey: .frameMs)
        bytes = try? c.decodeIfPresent(Int.self, forKey: .bytes)
        poster = (try? c.decodeIfPresent(String.self, forKey: .poster))?.lowercased()
    }

    public var isMoving: Bool { type == .mp4 }
    /// Shown aspect ratio (width / height). Never stretch: draw with this ratio, fit or fill.
    public var aspect: Double { Double(w) / Double(h) }
    /// Cache file name: <sha256>.<type>
    public var fileName: String { "\(sha256).\(type.rawValue)" }
}

public struct ArtBanner: Codable, Equatable, Sendable {
    public var scene: ArtAsset?
    public var art: ArtAsset?
    /// Horizontal place of `art`: 0 = right edge, 1 = left edge.
    public var artRight: Double
    /// Strength of the dark veil behind text, 0...1.
    public var dark: Double

    enum CodingKeys: String, CodingKey { case scene, art, dark; case artRight = "art_right" }

    public init(scene: ArtAsset?, art: ArtAsset?, artRight: Double = 0, dark: Double = 0.9) {
        self.scene = scene; self.art = art; self.artRight = artRight; self.dark = dark
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scene = try? c.decodeIfPresent(ArtAsset.self, forKey: .scene)
        art = try? c.decodeIfPresent(ArtAsset.self, forKey: .art)
        artRight = min(max((try? c.decodeIfPresent(Double.self, forKey: .artRight)) ?? 0, 0), 1)
        dark = min(max((try? c.decodeIfPresent(Double.self, forKey: .dark)) ?? 0.9, 0), 1)
    }
}

public struct ArtLogo: Codable, Equatable, Sendable {
    public var still: ArtAsset?
    public var motion: ArtAsset?

    public init(still: ArtAsset?, motion: ArtAsset?) { self.still = still; self.motion = motion }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        still = try? c.decodeIfPresent(ArtAsset.self, forKey: .still)
        motion = try? c.decodeIfPresent(ArtAsset.self, forKey: .motion)
    }
}

public struct ArtEra: Codable, Equatable, Sendable {
    public var title: String?
    public var image: ArtAsset?

    public init(title: String?, image: ArtAsset?) { self.title = title; self.image = image }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        image = try? c.decodeIfPresent(ArtAsset.self, forKey: .image)
    }
}

/// Decodes an array, skipping elements that fail to decode.
struct Lossy<T: Decodable>: Decodable {
    var items: [T]
    /// Accepts any JSON value, so the unkeyed container always moves past a bad element.
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) { out.append(v) } else { _ = try? c.decode(Skip.self) }
        }
        items = out
    }
}
