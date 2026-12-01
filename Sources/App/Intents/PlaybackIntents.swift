import AppIntents

// The things Siri and Shortcuts can make Gufy do. They run inside the app's own process,
// so they use the same player as the screens.

enum GufyIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notSignedIn
    case notFound
    case emptyMix

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSignedIn: return "Open Gufy and sign in to Plex first."
        case .notFound: return "Gufy could not find that in your library."
        case .emptyMix: return "That mix is empty right now. Listen a bit more and try again."
        }
    }
}

// The models, or an error when nobody is signed in.
@MainActor
private func readyModels() throws -> (app: AppModel, player: PlayerModel) {
    guard let app = AppServices.app, let player = AppServices.player, app.phase == .ready else {
        Log.shared.write("intent: not signed in")
        throw GufyIntentError.notSignedIn
    }
    return (app, player)
}

struct PlayAlbumIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play an album"
    static let description = IntentDescription("Plays an album from your library.")

    @Parameter(title: "Album") var album: AlbumEntity
    @Parameter(title: "Shuffle", default: false) var shuffle: Bool

    @MainActor func perform() async throws -> some IntentResult {
        let (app, player) = try readyModels()
        guard let found = app.index.albums.first(where: { $0.id == album.id }), !found.tracks.isEmpty else {
            Log.shared.write("intent: play album not found")
            throw GufyIntentError.notFound
        }
        if shuffle {
            player.playShuffled(tracks: found.tracks)
        } else {
            player.play(tracks: found.tracks, from: 0, shuffle: false)
        }
        Log.shared.write("intent: play album ok")
        return .result()
    }
}

struct PlayArtistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play an artist"
    static let description = IntentDescription("Shuffles the songs of an artist from your library.")

    @Parameter(title: "Artist") var artist: ArtistEntity

    @MainActor func perform() async throws -> some IntentResult {
        let (app, player) = try readyModels()
        guard let found = app.index.artists.first(where: { $0.name == artist.id }), !found.tracks.isEmpty else {
            Log.shared.write("intent: play artist not found")
            throw GufyIntentError.notFound
        }
        player.playShuffled(tracks: found.tracks)
        Log.shared.write("intent: play artist ok")
        return .result()
    }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a playlist"
    static let description = IntentDescription("Plays one of your Plex playlists.")

    @Parameter(title: "Playlist") var playlist: PlaylistEntity
    @Parameter(title: "Shuffle", default: false) var shuffle: Bool

    @MainActor func perform() async throws -> some IntentResult {
        let (app, player) = try readyModels()
        guard let found = app.index.playlists.first(where: { $0.key == playlist.id }), !found.tracks.isEmpty else {
            Log.shared.write("intent: play playlist not found")
            throw GufyIntentError.notFound
        }
        if shuffle {
            player.playShuffled(tracks: found.tracks)
        } else {
            player.play(tracks: found.tracks, from: 0, shuffle: false)
        }
        Log.shared.write("intent: play playlist ok")
        return .result()
    }
}

struct PlayMixIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a mix"
    static let description = IntentDescription("Plays one of your Made for you mixes.")

    @Parameter(title: "Mix") var mix: MixKind

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        guard let mixes = AppServices.mixes,
              let found = mixes.mixes.first(where: { $0.id == mix.rawValue }) else {
            Log.shared.write("intent: play mix empty")
            throw GufyIntentError.emptyMix
        }
        let tracks = mixes.tracks(of: found)
        guard !tracks.isEmpty else {
            Log.shared.write("intent: play mix empty")
            throw GufyIntentError.emptyMix
        }
        player.play(tracks: tracks, from: 0, shuffle: false)
        Log.shared.write("intent: play mix ok")
        return .result()
    }
}

struct ShuffleLibraryIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle all music"
    static let description = IntentDescription("Plays all the songs in your library in a smart random order.")

    @MainActor func perform() async throws -> some IntentResult {
        let (app, player) = try readyModels()
        let tracks = app.index.tracks
        guard !tracks.isEmpty else { throw GufyIntentError.notFound }
        player.playShuffled(tracks: tracks)
        Log.shared.write("intent: shuffle library ok")
        return .result()
    }
}

struct PauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause music"
    static let description = IntentDescription("Pauses the song that is playing.")

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        player.pause()
        Log.shared.write("intent: pause ok")
        return .result()
    }
}

struct ResumeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume music"
    static let description = IntentDescription("Carries on with the song that was paused.")

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        player.play()
        Log.shared.write("intent: resume ok")
        return .result()
    }
}

struct NextSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    static let description = IntentDescription("Skips to the next song.")

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        player.next()
        Log.shared.write("intent: next ok")
        return .result()
    }
}

struct PreviousSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let description = IntentDescription("Goes back to the previous song.")

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        player.previous()
        Log.shared.write("intent: previous ok")
        return .result()
    }
}

// On when playing, off when paused. The Control Center toggle uses this.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays or pauses the music.")

    @Parameter(title: "Playing") var value: Bool

    @MainActor func perform() async throws -> some IntentResult {
        let (_, player) = try readyModels()
        if value { player.play() } else { player.pause() }
        Log.shared.write("intent: set playing ok")
        return .result()
    }
}
