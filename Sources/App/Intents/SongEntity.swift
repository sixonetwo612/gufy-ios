import AppIntents

// A song, for "add this song to the queue". Not put into Spotlight (a library can have tens of
// thousands of songs); Siri and Shortcuts search it by name when asked. The id is Track.key.
struct SongEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Song"
    static let defaultQuery = SongQuery()

    let id: String
    let title: String
    let artist: String

    init(_ track: Track) {
        id = track.key
        title = track.title
        artist = track.artist
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artist)")
    }
}

struct SongQuery: EntityStringQuery {
    // The songs as they are right now (empty while nobody is signed in).
    @MainActor private func songs() -> [Track] {
        guard let app = AppServices.app, app.phase == .ready else { return [] }
        return app.index.tracks
    }

    func entities(for identifiers: [SongEntity.ID]) async throws -> [SongEntity] {
        let all = await songs()
        let wanted = Set(identifiers)
        let byId = Dictionary(all.filter { wanted.contains($0.key) }.map { ($0.key, $0) },
                              uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { byId[$0] }.map(SongEntity.init)
    }

    func entities(matching string: String) async throws -> [SongEntity] {
        let all = await songs()
        return IntentSearch.rank(all, query: string, limit: 20, name: { $0.title }).map(SongEntity.init)
    }

    func suggestedEntities() async throws -> [SongEntity] {
        // The song playing now first, then the most played ones.
        let all = await songs()
        let top = all.filter { ($0.viewCount ?? 0) > 0 }
            .sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
            .prefix(15)
        return top.map(SongEntity.init)
    }
}
