import Foundation
import Combine

// Batch 9e (Album story mode): remembers the album being played as a story and which card shows.
// It watches the player itself, so cards appear even while Now Playing is closed.
@MainActor
final class StoryModel: ObservableObject {
    static let shared = StoryModel()

    @Published private(set) var albumKey: String?
    @Published var card: StoryCard?

    private var cards: [String: StoryCard] = [:]   // by Track.key; empty until the era lookup is done
    private var trackKeys: Set<String> = []
    private var currentKey: String?                // the song playing now
    private var hideTask: Task<Void, Never>?
    private var buildTask: Task<Void, Never>?
    private var watcher: AnyCancellable?

    // Plays `album` from its first song as a story.
    func start(album: Album, player: PlayerModel) {
        guard !album.tracks.isEmpty else { return }
        stop()
        albumKey = album.id
        trackKeys = Set(album.tracks.map { $0.key })

        // Watch the queue: the first value is the song playing right now, so it only sets the baseline.
        watcher = player.$queue
            .map { $0.current?.track.key }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] key in
                Task { @MainActor in self?.songChanged(key) }
            }

        // Cards without era facts first, so the story works at once; the era lookup then improves them.
        let plays = Dictionary(album.tracks.map { ($0.key, $0.viewCount ?? 0) }, uniquingKeysWith: { a, _ in a })
        cards = Self.makeCards(album: album, era: nil, picture: nil, plays: plays)

        player.play(tracks: album.tracks, from: 0, shuffle: false)
        songChanged(album.tracks[0].key)

        // Look for the tracker era in the background; fill the cards in when it is ready.
        let id = album.id
        buildTask = Task { @MainActor [weak self] in
            let found = Self.findEra(album: album)
            guard !Task.isCancelled, let self = self, self.albumKey == id, let era = found.era else { return }
            self.cards = Self.makeCards(album: album, era: era, picture: found.picture, plays: plays)
            // Refresh the card that is showing now.
            if let key = self.card?.id, let fresh = self.cards[key] { self.card = fresh }
        }
    }

    func stop() {
        hideTask?.cancel(); hideTask = nil
        buildTask?.cancel(); buildTask = nil
        watcher = nil
        albumKey = nil
        card = nil
        cards = [:]
        trackKeys = []
        currentKey = nil
    }

    // Hides the card now (tap, or the timer ran out).
    func hideCard() {
        hideTask?.cancel(); hideTask = nil
        card = nil
    }

    // The song changed: show its card for a while, or end the story when it is not from the album.
    private func songChanged(_ key: String?) {
        guard albumKey != nil else { return }
        // No song for a moment (the queue being refilled) is not the end of the story.
        guard let key = key else { return }
        currentKey = key
        guard trackKeys.contains(key) else { stop(); return }
        hideTask?.cancel()
        guard let next = cards[key] else { card = nil; return }
        card = next
        let seconds = Self.seconds
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.card = nil
        }
    }

    // How long a card shows, from Settings.
    private static var seconds: Int {
        // integer(forKey:) also reads a launch argument ("-b9.storySeconds 60" in UI tests).
        let stored = UserDefaults.standard.integer(forKey: Batch9Keys.storySeconds)
        return stored > 0 ? stored : Batch9Keys.storySecondsDefault
    }

    private static func makeCards(album: Album, era: TrackerEra?, picture: String?, plays: [String: Int]) -> [String: StoryCard] {
        let list = AlbumStory.cards(tracks: album.tracks, albumYear: album.year, era: era,
                                    eraPicture: picture, plays: plays)
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // The tracker era with the album's name, and its picture, from the trackers already read.
    private static func findEra(album: Album) -> (era: TrackerEra?, picture: String?) {
        let store = TrackerStore.shared
        for source in store.sources {
            let eras = store.eras(sheet: source.sheetID, gid: source.eraGid)
            if let era = AlbumStory.matchEra(albumTitle: album.title, eras: eras) {
                let pictures = store.images[TrackerHelp.key(source.sheetID, source.eraGid)]
                return (era, pictures?[era.name])
            }
        }
        return (nil, nil)
    }
}
