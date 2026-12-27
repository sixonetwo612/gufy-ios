import Foundation

// Music videos on the artist page: the pure parts of reading Apple's public iTunes answers and making the
// YouTube search address. No network and no screen here (Tests/AppleVideosTests.swift).

// One music video of an artist, as kept on disk for a day.
struct AppleVideo: Codable, Equatable, Identifiable {
    let id: Int
    let title: String
    let artist: String
    let year: Int?
    let picture: String?     // a 16:9 picture's address (only Apple's own picture store)
    let seconds: Int?        // length
}

enum AppleVideos {
    static let most = 30
    static let freshSeconds: Double = 24 * 3600

    static func isFresh(savedAt: Double, now: Double) -> Bool {
        now >= savedAt && now - savedAt < freshSeconds
    }

    // The "results" rows of an iTunes answer; nil when the answer is not one (so it is not remembered).
    static func rows(_ data: Data) -> [[String: Any]]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = root["results"] as? [Any] else { return nil }
        return list.compactMap { $0 as? [String: Any] }
    }

    // The search answer -> the id of the artist whose name is really `name` (case and accents ignored),
    // the first one when several are. A similar name never counts.
    static func artistID(searchJSON: Data, name: String) -> Int? {
        let wanted = ArtistExtras.key(name)
        guard !wanted.isEmpty else { return nil }
        for row in rows(searchJSON) ?? [] {
            if let found = row["artistName"] as? String, ArtistExtras.key(found) == wanted,
               let id = row["artistId"] as? Int {
                return id
            }
        }
        return nil
    }

    // Only Apple's own picture store is ever fetched.
    static func isApplePicture(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "mzstatic.com" || host.hasSuffix(".mzstatic.com")
    }

    // The lookup answer -> the videos: newest first, each once (same id, or same artist and title), at most `most`.
    static func videos(lookupJSON: Data) -> [AppleVideo] {
        var found: [(released: String, video: AppleVideo)] = []
        for row in rows(lookupJSON) ?? [] {
            guard row["kind"] as? String == "music-video",
                  let id = row["trackId"] as? Int,
                  let title = row["trackName"] as? String, !title.isEmpty else { continue }
            let released = (row["releaseDate"] as? String) ?? ""
            let small = (row["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "640x360bb")
            let video = AppleVideo(
                id: id, title: title, artist: (row["artistName"] as? String) ?? "",
                year: Int(released.prefix(4)),
                picture: small.flatMap { isApplePicture($0) ? $0 : nil },
                seconds: (row["trackTimeMillis"] as? Int).map { $0 / 1000 })
            found.append((released, video))
        }
        // ISO dates sort as text; the id settles ties so the order never changes between reads.
        found.sort { $0.released != $1.released ? $0.released > $1.released : $0.video.id < $1.video.id }
        var ids: Set<Int> = []
        var names: Set<String> = []
        var out: [AppleVideo] = []
        for item in found {
            let name = ArtistExtras.key(item.video.artist) + "\u{1f}" + ArtistExtras.key(item.video.title)
            guard !ids.contains(item.video.id), !names.contains(name) else { continue }
            ids.insert(item.video.id)
            names.insert(name)
            out.append(item.video)
        }
        return Array(out.prefix(most))
    }

    // A YouTube search for "<artist> <title> official video". Everything but plain letters and digits is encoded.
    static func watchURL(artist: String, title: String) -> URL? {
        URL(string: "https://www.youtube.com/results?search_query="
            + GufyServerClient.percentEncoded("\(artist) \(title) official video"))
    }
}

// Made-up videos for the demo (-FakePlex), so the UI tests never use the network.
enum AppleVideosFake {
    static func videos(artist: String) -> [AppleVideo] {
        [AppleVideo(id: 1, title: "Paper Lanterns", artist: artist, year: 2024, picture: nil, seconds: 215),
         AppleVideo(id: 2, title: "A Much Longer Video Title That Needs Two Lines", artist: artist,
                    year: 2022, picture: nil, seconds: 198),
         AppleVideo(id: 3, title: "Northern Signal", artist: artist, year: 2019, picture: nil, seconds: 241)]
    }
}
