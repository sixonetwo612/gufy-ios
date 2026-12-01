import AppIntents

// How Siri and Shortcuts find albums, artists and playlists in the library.
// The library is read on the main actor; the ranking runs off it.

// The library as it is right now (nil when the app is not signed in and ready).
@MainActor
private func currentIndex() -> LibraryIndex? {
    guard let app = AppServices.app, app.phase == .ready else { return nil }
    return app.index
}

// How often Plex says the songs were played, as a number to sort by.
private func plays(_ tracks: [Track]) -> Int {
    tracks.reduce(0) { $0 + ($1.viewCount ?? 0) }
}

// Items sorted by play count (most first, ties keep their order); those never played are dropped.
private func mostPlayed<T>(_ items: [T], tracks: (T) -> [Track]) -> [T] {
    let counted = items.enumerated().map { (count: plays(tracks($0.element)), position: $0.offset, item: $0.element) }
    return counted
        .filter { $0.count > 0 }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.position < $1.position }
        .map { $0.item }
}

struct AlbumQuery: EntityStringQuery {
    func entities(for identifiers: [AlbumEntity.ID]) async throws -> [AlbumEntity] {
        guard let index = await currentIndex() else { return [] }
        let wanted = Set(identifiers)
        let byId = Dictionary(index.albums.filter { wanted.contains($0.id) }.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { byId[$0] }.map(AlbumEntity.init)
    }

    func entities(matching string: String) async throws -> [AlbumEntity] {
        guard let index = await currentIndex() else { return [] }
        return IntentSearch.rank(index.albums, query: string, limit: 20, name: { $0.title })
            .map(AlbumEntity.init)
    }

    func suggestedEntities() async throws -> [AlbumEntity] {
        guard let index = await currentIndex() else { return [] }
        // Most played first (Plex's play counts); a library with no counts shows the newest.
        let top = mostPlayed(index.albums, tracks: { $0.tracks })
        return (top.isEmpty ? index.recentlyAdded : top).prefix(15).map(AlbumEntity.init)
    }
}

struct ArtistQuery: EntityStringQuery {
    func entities(for identifiers: [ArtistEntity.ID]) async throws -> [ArtistEntity] {
        guard let index = await currentIndex() else { return [] }
        let wanted = Set(identifiers)
        let byId = Dictionary(index.artists.filter { wanted.contains($0.name) }.map { ($0.name, $0) },
                              uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { byId[$0] }.map(ArtistEntity.init)
    }

    func entities(matching string: String) async throws -> [ArtistEntity] {
        guard let index = await currentIndex() else { return [] }
        return IntentSearch.rank(index.artists, query: string, limit: 20, name: { $0.name })
            .map(ArtistEntity.init)
    }

    func suggestedEntities() async throws -> [ArtistEntity] {
        guard let index = await currentIndex() else { return [] }
        var artists = mostPlayed(index.artists, tracks: { $0.tracks })
        if artists.isEmpty {
            // No counts: the artists of the newest albums.
            let byName = Dictionary(index.artists.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
            var seen = Set<String>()
            for album in index.recentlyAdded {
                if let artist = byName[album.artist], seen.insert(artist.name).inserted { artists.append(artist) }
            }
        }
        return artists.prefix(15).map(ArtistEntity.init)
    }
}

struct PlaylistQuery: EntityStringQuery {
    func entities(for identifiers: [PlaylistEntity.ID]) async throws -> [PlaylistEntity] {
        guard let index = await currentIndex() else { return [] }
        let wanted = Set(identifiers)
        let byId = Dictionary(index.playlists.filter { wanted.contains($0.key) }.map { ($0.key, $0) },
                              uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { byId[$0] }.map(PlaylistEntity.init)
    }

    func entities(matching string: String) async throws -> [PlaylistEntity] {
        guard let index = await currentIndex() else { return [] }
        return IntentSearch.rank(index.playlists, query: string, limit: 20, name: { $0.title })
            .map(PlaylistEntity.init)
    }

    func suggestedEntities() async throws -> [PlaylistEntity] {
        guard let index = await currentIndex() else { return [] }
        let top = mostPlayed(index.playlists, tracks: { $0.tracks })
        return (top.isEmpty ? index.playlists : top).prefix(30).map(PlaylistEntity.init)
    }
}
