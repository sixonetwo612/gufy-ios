import Foundation

// What the phone is connected to right now (from NWPathMonitor in the app).
struct NetworkState: Equatable {
    var isOnline = true
    var isExpensive = false     // mobile data or a personal hotspot
    var isConstrained = false   // Low Data Mode
    var onWiFi = false
}

// The quality setting in Settings.
enum PlaybackQuality: String, CaseIterable, Identifiable {
    case automatic, original, smaller
    var id: String { rawValue }

    static let storageKey = "playbackQuality"
    // The size of the smaller version: an MP3 made by Plex's transcoder.
    static let smallerKbps = 192
    // The high quality version used on mobile data.
    static let highKbps = 320

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .original: return "Original"
        case .smaller: return "Smaller"
        }
    }

    // The saved setting (Automatic when nothing is saved).
    static func saved(_ defaults: UserDefaults = .standard) -> PlaybackQuality {
        return defaults.string(forKey: storageKey).flatMap(PlaybackQuality.init(rawValue:)) ?? .automatic
    }

    // Original on Wi-Fi; high quality (320 kbps) on mobile data; the smaller version in Low Data Mode.
    func variant(on network: NetworkState) -> PlaybackVariant {
        switch self {
        case .original: return .original
        case .smaller: return .transcode(kbps: PlaybackQuality.smallerKbps)
        case .automatic:
            if network.isConstrained {
                return .transcode(kbps: PlaybackQuality.smallerKbps)
            }
            if network.isExpensive {
                return .transcode(kbps: PlaybackQuality.highKbps)
            }
            return .original
        }
    }
}

// Which version of a song is played.
enum PlaybackVariant: Equatable {
    case original
    case transcode(kbps: Int)

    // Part of the cache file's name, so the two versions never mix.
    var tag: String {
        switch self {
        case .original: return "o"
        case .transcode(let kbps): return "t\(kbps)"
        }
    }
}

// Everything needed to get one song: how to download it whole, how to stream it,
// and the name it gets in the song cache.
struct PlaybackSource {
    let cacheKey: String
    let fileExtension: String
    let request: URLRequest     // the whole-file download (the token is in a header)
    let streamURL: URL          // playing straight from the server (the token is in the address)
    var fileName: String { cacheKey + "." + fileExtension }

    // The source for one song, or nil when the addresses cannot be built.
    static func make(server: PlexServer, track: Track, variant: PlaybackVariant,
                     clientID: String, session: String = PlexClient.newSessionID()) -> PlaybackSource? {
        let identity = server.machine.isEmpty ? server.uri : server.machine
        let key = Format.fnv1a64Hex("\(identity)|\(track.key)|\(variant.tag)")
        switch variant {
        case .original:
            guard let stream = PlexClient.streamURL(server: server, part: track.part),
                  let plain = URL(string: server.uri + track.part) else { return nil }
            return PlaybackSource(cacheKey: key, fileExtension: PlaybackSource.fileExtension(for: track),
                                  request: songRequest(plain, token: server.token, clientID: clientID),
                                  streamURL: stream)
        case .transcode(let kbps):
            let metadata = PlexClient.metadataURL(server: server, key: track.key)
            guard let stream = PlexClient.transcodeURL(metadataURL: metadata, kbps: kbps,
                                                       clientID: clientID, session: session) else { return nil }
            return PlaybackSource(cacheKey: key, fileExtension: "mp3",
                                  request: songRequest(stream, token: server.token, clientID: clientID),
                                  streamURL: stream)
        }
    }

    // A file name ending AVPlayer understands, from the song's container (flac, mp3, m4a...).
    static func fileExtension(for track: Track) -> String {
        let clean = track.container.lowercased().filter { $0.isLetter || $0.isNumber }
        return clean.isEmpty ? "mp3" : clean
    }

    private static func songRequest(_ url: URL, token: String, clientID: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        request.setValue(clientID, forHTTPHeaderField: "X-Plex-Client-Identifier")
        request.setValue(PlexClient.product, forHTTPHeaderField: "X-Plex-Product")
        return request
    }
}

// The playback addresses, ported from the desktop player's `plex.rs`
// (`stream_url`, `transcode_url`, `metadata_url`).
extension PlexClient {
    // The song file itself, played straight from the server.
    static func streamURL(server: PlexServer, part: String) -> URL? {
        return URL(string: "\(server.uri)\(part)?X-Plex-Token=\(encode(server.token))")
    }

    // The page that describes one song (its address carries the token).
    static func metadataURL(server: PlexServer, key: String) -> String {
        return "\(server.uri)/library/metadata/\(key)?X-Plex-Token=\(encode(server.token))"
    }

    // A smaller MP3 made by Plex's transcoder, from a song's metadata address.
    // Nil when the address has no song number or no token.
    static func transcodeURL(metadataURL: String, kbps: Int, clientID: String, session: String) -> URL? {
        let pieces = metadataURL.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let address = String(pieces[0])
        let query = pieces.count > 1 ? String(pieces[1]) : ""
        let marker = "/library/metadata/"
        guard let found = address.range(of: marker) else { return nil }
        let key = String(address[found.upperBound...].prefix(while: { $0.isASCII && $0.isNumber }))
        let prefix = "X-Plex-Token="
        guard let pair = query.split(separator: "&").first(where: { $0.hasPrefix(prefix) }) else { return nil }
        let token = String(pair.dropFirst(prefix.count))
        if key.isEmpty || token.isEmpty { return nil }
        let base = String(address[..<found.lowerBound])
        let client = clientID.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        return URL(string: "\(base)/music/:/transcode/universal/start.mp3?path=%2Flibrary%2Fmetadata%2F\(key)"
                   + "&mediaIndex=0&partIndex=0&protocol=http&directPlay=0&directStream=0"
                   + "&musicBitrate=\(kbps)&maxAudioBitrate=\(kbps)&session=\(session)"
                   + "&X-Plex-Token=\(token)&X-Plex-Client-Identifier=\(client)"
                   + "&X-Plex-Product=Gufy%20Player&X-Plex-Platform=iOS")
    }

    // A fresh id for one transcode, like "gufy-3f9a..." (letters and digits only).
    static func newSessionID() -> String {
        return "gufy-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}
