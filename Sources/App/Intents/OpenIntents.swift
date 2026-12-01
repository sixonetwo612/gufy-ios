import AppIntents

// What runs when a Spotlight result is tapped: remember which page was asked for.
// The tab view (RootView.swift) then switches tab and shows it.

struct OpenAlbumIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Album"

    @Parameter(title: "Album")
    var target: AlbumEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.router.pending = .album(target.id)
        return .result()
    }
}

struct OpenArtistIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Artist"

    @Parameter(title: "Artist")
    var target: ArtistEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.router.pending = .artist(target.id)
        return .result()
    }
}

struct OpenPlaylistIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Playlist"

    @Parameter(title: "Playlist")
    var target: PlaylistEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.router.pending = .playlist(target.id)
        return .result()
    }
}
