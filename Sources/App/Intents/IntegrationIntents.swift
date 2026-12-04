import AppIntents

// More things Siri and Shortcuts can do: like the song playing, add a song or an album to the
// queue, and set the sleep timer. They use the same like, queue and timer code as the screens.

enum QueuePlace: String, AppEnum {
    case next
    case last

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place in queue"
    static let caseDisplayRepresentations: [QueuePlace: DisplayRepresentation] = [
        .next: "Play next",
        .last: "Play last",
    ]
}

enum IntegrationIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notSignedIn
    case notFound
    case nothingPlaying

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSignedIn: return "Open Gufy and sign in to Plex first."
        case .notFound: return "Gufy could not find that in your library."
        case .nothingPlaying: return "Nothing is playing in Gufy right now."
        }
    }
}

@MainActor
private func models() throws -> (app: AppModel, player: PlayerModel) {
    guard let app = AppServices.app, let player = AppServices.player, app.phase == .ready else {
        throw IntegrationIntentError.notSignedIn
    }
    return (app, player)
}

// Likes the song that is playing. It never takes a like away (a second ask does nothing).
struct LikeCurrentSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Like this song"
    static let description = IntentDescription("Likes the song that is playing in Gufy.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, player) = try models()
        guard let track = player.currentTrack, let listening = AppServices.listening else {
            throw IntegrationIntentError.nothingPlaying
        }
        let wasNew = listening.likeIfNeeded(track)
        Log.shared.write("intent: like ok")
        return .result(dialog: wasNew ? "Liked \(track.title)." : "You already like \(track.title).")
    }
}

struct AddAlbumToQueueIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Add an album to the queue"
    static let description = IntentDescription("Puts an album next in the queue, or at the end of it.")

    @Parameter(title: "Album") var album: AlbumEntity
    @Parameter(title: "Where", default: .next) var place: QueuePlace

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let (app, player) = try models()
        guard let found = app.index.albums.first(where: { $0.id == album.id }), !found.tracks.isEmpty else {
            throw IntegrationIntentError.notFound
        }
        if place == .next { player.playNext(found.tracks) } else { player.playLast(found.tracks) }
        Log.shared.write("intent: queue album ok")
        return .result(dialog: place == .next ? "\(found.title) will play next." : "Added \(found.title) to the end of the queue.")
    }
}

struct AddSongToQueueIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Add a song to the queue"
    static let description = IntentDescription("Puts a song next in the queue, or at the end of it.")

    @Parameter(title: "Song") var song: SongEntity
    @Parameter(title: "Where", default: .next) var place: QueuePlace

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let (app, player) = try models()
        guard let found = app.index.tracks.first(where: { $0.key == song.id }) else {
            throw IntegrationIntentError.notFound
        }
        if place == .next { player.playNext([found]) } else { player.playLast([found]) }
        Log.shared.write("intent: queue song ok")
        return .result(dialog: place == .next ? "\(found.title) will play next." : "Added \(found.title) to the end of the queue.")
    }
}

// The same sleep timer as the player's moon menu: after the minutes the song playing finishes, then the music stops.
struct SetSleepTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Set a sleep timer"
    static let description = IntentDescription("Stops the music after some minutes, when the song playing has finished.")

    @Parameter(title: "Minutes", default: 30, inclusiveRange: (1, 720),
               requestValueDialog: "How many minutes?")
    var minutes: Int

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, player) = try models()
        guard player.currentTrack != nil else { throw IntegrationIntentError.nothingPlaying }
        player.sleepTimer.start(minutes: minutes)
        Log.shared.write("intent: sleep timer ok")
        return .result(dialog: "The music will stop in \(minutes) minutes.")
    }
}
