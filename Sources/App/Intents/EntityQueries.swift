import AppIntents

// TODO(builder-intents): fill in these queries (see the brief). Stubs return nothing.

struct AlbumQuery: EntityStringQuery {
    func entities(for identifiers: [AlbumEntity.ID]) async throws -> [AlbumEntity] { [] }
    func entities(matching string: String) async throws -> [AlbumEntity] { [] }
    func suggestedEntities() async throws -> [AlbumEntity] { [] }
}

struct ArtistQuery: EntityStringQuery {
    func entities(for identifiers: [ArtistEntity.ID]) async throws -> [ArtistEntity] { [] }
    func entities(matching string: String) async throws -> [ArtistEntity] { [] }
    func suggestedEntities() async throws -> [ArtistEntity] { [] }
}

struct PlaylistQuery: EntityStringQuery {
    func entities(for identifiers: [PlaylistEntity.ID]) async throws -> [PlaylistEntity] { [] }
    func entities(matching string: String) async throws -> [PlaylistEntity] { [] }
    func suggestedEntities() async throws -> [PlaylistEntity] { [] }
}
