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
        AppShortcut(
            intent: LikeCurrentSongIntent(),
            phrases: [
                "Like this song in \(.applicationName)",
                "Like the song playing in \(.applicationName)",
            ],
            shortTitle: "Like this song",
            systemImageName: "heart"
        )
        AppShortcut(
            intent: AddAlbumToQueueIntent(),
            phrases: [
                "Add \(\.$album) to the queue in \(.applicationName)",
                "Queue the album \(\.$album) in \(.applicationName)",
            ],
            shortTitle: "Queue an album",
            systemImageName: "text.append"
        )
        AppShortcut(
            intent: AddSongToQueueIntent(),
            phrases: [
                "Add the song \(\.$song) to the queue in \(.applicationName)",
                "Queue the song \(\.$song) in \(.applicationName)",
            ],
            shortTitle: "Queue a song",
            systemImageName: "text.insert"
        )
        AppShortcut(
            intent: SetSleepTimerIntent(),
            phrases: [
                "Set a sleep timer in \(.applicationName)",
                "Stop the music later in \(.applicationName)",
            ],
            shortTitle: "Sleep timer",
            systemImageName: "moon.zzz"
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
