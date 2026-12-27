import SwiftUI

// Batch 8 (B4): four extra shelves on Home. Each one hides itself when it has nothing to show.
// Order: Unreleased, Mood tiles, Albums not finished, On this day.
struct HomeShelves: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var traitsStore = TraitsStore.shared
    @ObservedObject private var suggest = SuggestLessStore.shared

    @State private var moodTiles: [MoodTile] = []
    @State private var unfinished: [Album] = []
    @State private var onThisDay: [(track: Track, yearsAgo: Int)] = []
    @State private var weatherTracks: [Track] = []

    // Changes whenever something the shelves depend on changes, so the task below reruns.
    private var stamp: String {
        "\(model.index.playsStamp)-\(traitsStore.known)-\(listening.historyVersion)-\(suggest.version)-\(SuggestLess.day())"
    }

    private var unreleased: [Album] {
        model.index.albums.filter { HomeShelfMath.isUnreleasedEra($0.title) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if !unreleased.isEmpty {
                albumShelf(title: "Unreleased", albums: unreleased, id: "shelfUnreleased")
            }
            RediscoveryShelf()          // Batch 9d: one forgotten song a day
            FriendsShelf()              // Batch 9c: friends now playing
            ListenAlongEntry()          // Batch 9c: listen along with a friend
            BlendsShelf()               // Batch 9c: blends with friends
            TrackerLinks(artist: nil)   // Batch 9a: leak trackers shelf
            WeatherMixShelf(tracks: weatherTracks)   // Batch 9d: weather and time mix
            StepTempoShelf()            // Batch 9e: songs that fit your steps
            if !moodTiles.isEmpty {
                moodShelf
            }
            if !unfinished.isEmpty {
                albumShelf(title: "Pick up where you left off", albums: unfinished, id: "shelfNotFinished")
            }
            if !onThisDay.isEmpty {
                onThisDayShelf
            }
            MomentsShelf()              // Batch 9d: saved song moments
        }
        .task(id: stamp) { await reload() }
        .modifier(WeatherMixSongs(tracks: $weatherTracks))
    }

    // MARK: shelves

    private func albumShelf(title: String, albums: [Album], id: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle(title).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink {
                            AlbumView(album: album)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverView(thumb: album.thumb, title: album.title)
                                Text(HomeShelfMath.eraName(album.title))
                                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                    .lineLimit(1)
                                Text(album.artist)
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 150)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(HomeShelfMath.eraName(album.title)) by \(album.artist)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityIdentifier(id)
    }

    private var moodShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle("Moods").accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(moodTiles) { tile in
                        Button {
                            Task { try? await MoodMixStarter.start(moodRaw: tile.mood.rawValue) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tile.mood.title)
                                    .font(Velvet.Font.semibold(16, relativeTo: .headline))
                                    .foregroundColor(Velvet.Color.text)
                                Text(tile.count == 1 ? "1 song" : "\(tile.count) songs")
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            .padding(14)
                            .frame(width: 130, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(tile.mood.title) mix, \(tile.count) songs")
                        .accessibilityHint("Starts a \(tile.mood.title.lowercased()) mix")
                        .accessibilityIdentifier("moodTile-\(tile.mood.rawValue)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityIdentifier("shelfMoods")
    }

    private var onThisDayShelf: some View {
        let queue = onThisDay.map { $0.track }
        return VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle("On this day").accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(onThisDay.enumerated()), id: \.offset) { index, item in
                        Button { player.play(tracks: queue, from: index) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverView(thumb: item.track.thumb, title: item.track.album)
                                Text(item.track.title)
                                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                    .lineLimit(1)
                                Text(Self.yearsLabel(item.yearsAgo))
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            .frame(width: 150)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.track.title), \(Self.yearsLabel(item.yearsAgo))")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityIdentifier("shelfOnThisDay")
    }

    static func yearsLabel(_ years: Int) -> String {
        years == 1 ? "1 year ago" : "\(years) years ago"
    }

    // MARK: data

    private func reload() async {
        let tracks = model.index.tracks

        // Held-back songs are not counted. Worked out off the main thread: the library is big.
        let held = suggest.list
        let open = await Task.detached(priority: .userInitiated) { held.allowed(tracks, day: SuggestLess.day()) }.value
        if Task.isCancelled { return }

        // Mood tiles: the mood of every song that has traits.
        let moods: [Mood] = open.compactMap { track in
            traitsStore.traits(for: track).map { Mood.of($0) }
        }
        moodTiles = MoodTiles.tiles(moods: moods, minCount: 5)

        // The play history: which songs were played, and when.
        let snap = await listening.historySnapshot()
        if Task.isCancelled { return }

        // Albums not finished.
        var albumOfTrack: [String: String] = [:]
        var trackCounts: [String: Int] = [:]
        for album in model.index.albums {
            trackCounts[album.id] = album.tracks.count
            for t in album.tracks { albumOfTrack[t.key] = album.id }
        }
        var played: [String: Set<String>] = [:]
        for record in snap.records {
            if let album = albumOfTrack[record.track] { played[album, default: []].insert(record.track) }
        }
        for row in snap.archive.rows where row.plays > 0 {
            if let album = albumOfTrack[row.track] { played[album, default: []].insert(row.track) }
        }
        let byId = Dictionary(model.index.albums.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        unfinished = HomeShelfMath.albumsNotFinished(played: played, trackCounts: trackCounts)
            .compactMap { byId[$0] }

        // On this day.
        let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let plays = snap.records.map { (key: $0.track, at: Date(timeIntervalSince1970: TimeInterval($0.time))) }
        let picked = OnThisDay.pick(plays: plays, today: Date(), calendar: .current)
        onThisDay = picked.compactMap { entry in
            byKey[entry.key].map { (track: $0, yearsAgo: entry.yearsAgo) }
        }
    }
}
