import Foundation

// Which pages the cover's menu may open for a song. Only pages that really exist in the
// library are offered, because the app silently drops an unknown id.
enum CoverRoutes {
    // The id of the album that holds this song, or nil when the library does not know it.
    static func albumID(for track: Track, albums: [Album]) -> String? {
        // The album that lists this very song is the safest match.
        if let found = albums.first(where: { album in album.tracks.contains(where: { $0.key == track.key }) }) {
            return found.id
        }
        // Otherwise the album key the song carries.
        if !track.albumKey.isEmpty, albums.contains(where: { $0.id == track.albumKey }) {
            return track.albumKey
        }
        return nil
    }

    // The artist's name as the library spells it (the album artist), or nil when it is not there.
    static func artistName(for track: Track, artists: [Artist]) -> String? {
        guard !track.artist.isEmpty else { return nil }
        return artists.first(where: { $0.name == track.artist })?.name
    }
}
