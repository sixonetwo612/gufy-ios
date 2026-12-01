import AppIntents

// The phrases Siri knows without any set-up, and the tiles in the Shortcuts app.
struct GufyShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .purple

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShuffleLibraryIntent(),
            phrases: [
                "Shuffle my music in \(.applicationName)",
                "Shuffle \(.applicationName)",
                "Play music in \(.applicationName)",
            ],
            shortTitle: "Shuffle all",
            systemImageName: "shuffle"
        )
        AppShortcut(
            intent: PlayMixIntent(),
            phrases: [
                "Play \(\.$mix) in \(.applicationName)",
                "Play my \(\.$mix) mix in \(.applicationName)",
            ],
            shortTitle: "Play a mix",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: PlayAlbumIntent(),
            phrases: [
                "Play \(\.$album) in \(.applicationName)",
                "Play the album \(\.$album) in \(.applicationName)",
            ],
            shortTitle: "Play an album",
            systemImageName: "square.stack"
        )
        AppShortcut(
            intent: PlayArtistIntent(),
            phrases: [
                "Play music by \(\.$artist) in \(.applicationName)",
                "Shuffle \(\.$artist) in \(.applicationName)",
            ],
            shortTitle: "Play an artist",
            systemImageName: "music.mic"
        )
        AppShortcut(
            intent: PlayPlaylistIntent(),
            phrases: [
                "Play the playlist \(\.$playlist) in \(.applicationName)",
                "Play my playlist \(\.$playlist) in \(.applicationName)",
            ],
            shortTitle: "Play a playlist",
            systemImageName: "music.note.list"
        )
    }
}

@MainActor
enum GufyShortcutsUpdater {
    // Called when the library changed: refresh the values Siri phrases can name.
    static func libraryChanged() {
        GufyShortcuts.updateAppShortcutParameters()
    }
}
