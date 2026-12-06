import SwiftUI

// MARK: building blocks

// An album cover with its title and artist underneath.
struct AlbumTile: View {
    let album: Album
    var width: CGFloat? = nil
    var titleSize: CGFloat = 15     // smaller when the grid shows more albums across
    var artistSize: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(thumb: album.thumb, title: album.title, motion: MotionAlbum(album: album),
                      motionIdSuffix: ".grid")
            Text(album.title)
                .font(Velvet.Font.semibold(titleSize, relativeTo: .subheadline))
                .lineLimit(1)
            Text(album.artist)
                .font(Velvet.Font.medium(artistSize, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
                .lineLimit(1)
        }
        .frame(width: width)
    }
}

// One song in a list: number (on album pages) or a small cover, title, artist, length.
struct TrackRow: View {
    @EnvironmentObject private var downloads: DownloadsModel
    let track: Track
    var showNumber = false
    var position: Int?        // when set, this list position (1, 2, 3...) replaces the album track number
    var plays = 0             // shown as "N plays" when above 0

    private var subtitle: String {
        // Album page (numbered by album order): only "feat. <guest>", not the album artist.
        let albumPage = showNumber && position == nil
        let base = albumPage ? GuestLine.text(songArtist: track.trackArtist, albumArtist: track.artist, title: track.title)
            : showNumber ? track.trackArtist : "\(track.shownArtist) · \(track.album)"
        guard plays > 0 else { return base }
        return (base.isEmpty ? "" : base + " · ") + "\(plays) \(plays == 1 ? "play" : "plays")"
    }

    var body: some View {
        HStack(spacing: 12) {
            if showNumber {
                Text(position.map { "\($0)" } ?? track.number.map { "\($0)" } ?? "")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                    .frame(width: 28, alignment: .trailing)
            } else {
                CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 4,
                          motion: MotionAlbum(track: track))
                    .frame(width: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .lineLimit(1)
                let second = subtitle
                if !second.isEmpty {
                    Text(second)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text(Format.duration(ms: track.durationMs))
                .font(Velvet.Font.medium(12, relativeTo: .caption))
                .monospacedDigit()
                .foregroundColor(Velvet.Color.muted)
            // A small mark when this song is saved on the phone.
            if downloads.isDownloaded(trackKey: track.key) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityLabel("Downloaded")
                    .accessibilityIdentifier("downloadedMark")
            }
        }
        // With no network (or Offline mode) songs that cannot play are dimmed but stay visible.
        .opacity(downloads.playsOnlyLocal && !downloads.canPlay(track) ? 0.4 : 1)
    }
}

// A song row you can tap to play from there: the queue becomes the list it is shown in.
struct PlayableRow: View {
    @EnvironmentObject private var player: PlayerModel
    let queue: [Track]
    let index: Int            // the row's place in `queue`: this is the song that plays
    var showNumber = false

    var body: some View {
        // The list can change under a row for a moment; a row past the end shows nothing.
        if queue.indices.contains(index) {
            let track = queue[index]
            Button(action: { player.play(tracks: queue, from: index) }) {
                HStack {
                    TrackRow(track: track, showNumber: showNumber)
                    if player.currentTrack?.key == track.key {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .velvetRow(current: player.currentTrack?.key == track.key)
            .accessibilityIdentifier("trackRow")
            .trackMenu(for: track)
            .listQueueSwipe(for: track)
        }
    }
}

// Opens the Settings sheet (test tone, log, sign out).
struct SettingsButton: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tone: TonePlayer
    @State private var showing = false

    var body: some View {
        Button(action: { showing = true }) {
            Image(systemName: "gearshape")
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("settingsButton")
        .sheet(isPresented: $showing) {
            SettingsView()
                .environmentObject(model)
                .environmentObject(tone)
        }
    }
}

// A line shown while the library loads or when something went wrong.
struct StatusLine: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let message = model.message {
            HStack(spacing: 8) {
                if model.isRefreshing { ProgressView() }
                Text(message)
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
            }
        }
    }
}

// MARK: Home

// The "Downloads" row on the home page: opens the list of albums and playlists kept on the phone.
private struct DownloadsEntry: View {
    var body: some View {
        NavigationLink {
            DownloadsView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle")
                    .font(.title3)
                    .foregroundColor(Velvet.Color.muted)
                Text("Downloads")
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .velvetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("downloadsEntry")
    }
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @State private var picks: [Track] = []
    @State private var showStats = false
    @Binding var path: [PageRoute]

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        case 18..<23: return "Good evening"
        default: return "Good night"
        }
    }

    // Five songs from all over the library; the same ones all day, new ones tomorrow.
    static func pickSongs(from tracks: [Track]) -> [Track] {
        let total = tracks.count
        guard total > 0 else { return [] }
        let count = min(5, total)
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let start = (day * 7919) % total
        let step = max(1, total / count)
        return (0..<count).map { tracks[(start + $0 * step) % total] }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    StatusLine()
                        .padding(.horizontal, 20)

                    PinnedShelf()

                    ContinueHero()
                        .padding(.horizontal, 16)

                    DownloadsEntry()
                        .padding(.horizontal, 16)

                    MadeForYouShelf()
                    BuildSetEntry()
                    YourWeekCard(open: { showStats = true })

                    if !picks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            VelvetSectionTitle("Quick picks")
                            LazyVStack(spacing: 4) {
                                ForEach(Array(picks.indices), id: \.self) { index in
                                    CardTrackRow(queue: picks, index: index)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    if !model.index.recentlyAdded.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            VelvetSectionTitle("Recently added")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(model.index.recentlyAdded) { album in
                                        NavigationLink {
                                            AlbumView(album: album)
                                        } label: {
                                            AlbumTile(album: album, width: 150)
                                        }
                                        .buttonStyle(.plain)
                                        .pinMenu(.album, id: album.id)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }

                    if !model.index.playlists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            VelvetSectionTitle("Playlists")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(model.index.playlists) { playlist in
                                        NavigationLink {
                                            PlaylistView(playlist: playlist)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                CoverView(thumb: playlist.tracks.first?.thumb, title: playlist.title)
                                                Text(playlist.title)
                                                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                                    .lineLimit(1)
                                                Text(playlist.tracks.count == 1 ? "1 song" : "\(playlist.tracks.count) songs")
                                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                                    .foregroundColor(Velvet.Color.muted)
                                            }
                                            .frame(width: 150)
                                        }
                                        .buttonStyle(.plain)
                                        .pinMenu(.playlist, id: playlist.key)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }

                    if !model.index.artists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            VelvetSectionTitle("Artists")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(model.index.artists) { artist in
                                        NavigationLink {
                                            ArtistView(artist: artist)
                                        } label: {
                                            VStack(spacing: 6) {
                                                CoverView(thumb: artist.thumb, title: artist.name)
                                                    .clipShape(Circle())
                                                    .frame(width: 100)
                                                Text(artist.name)
                                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                                    .lineLimit(1)
                                                    .frame(width: 100)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .pinMenu(.artist, id: artist.name)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .velvetPlayerWash()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
            .refreshable {
                await model.refreshNow()
            }
            .task(id: model.index.tracks.count) {
                picks = HomeView.pickSongs(from: model.index.tracks)
                mixes.refreshIfDue()
            }
        }
        .undoBanner()
    }

    // The caps date, the serif greeting and the library numbers as small pills.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                    Text(greeting)
                        .font(Velvet.Font.pageTitle)
                        .foregroundColor(Velvet.Color.text)
                        .accessibilityIdentifier("greeting")
                }
                Spacer()
                SettingsButton()
                    .font(.title3)
                    .foregroundColor(Velvet.Color.text)
                    .frame(width: 44, height: 44)
            }
            Button(action: { showStats = true }) {
                HStack(spacing: 6) {
                    VelvetTag(text: "\(model.index.albums.count) albums")
                    VelvetTag(text: "\(model.index.artists.count) artists")
                    VelvetTag(text: "\(model.index.tracks.count) songs")
                    VelvetTag(text: "Stats", icon: "chart.bar.fill", highlighted: true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("statsButton")
            .accessibilityLabel("Your listening stats")
            .sheet(isPresented: $showStats) {
                StatsView()
                    .environmentObject(model)
                    .environmentObject(listening)
                    .environmentObject(mixes)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}

// "Pinned": albums, playlists and artists the user pinned, newest pin first. Hidden when empty.
private struct PinnedShelf: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var pins = PinnedModel.shared

    var body: some View {
        // Pins whose album, artist or playlist is no longer in the library are skipped.
        let items = pins.list.items.filter { exists($0) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                VelvetSectionTitle("Pinned")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items) { item in
                            tile(item)
                                .pinMenu(item.kind, id: item.itemID)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .accessibilityIdentifier("pinnedShelf")
        }
    }

    private func exists(_ item: PinnedItem) -> Bool {
        switch item.kind {
        case .album: return model.index.albums.contains { $0.id == item.itemID }
        case .artist: return model.index.artists.contains { $0.name == item.itemID }
        case .playlist: return model.index.playlists.contains { $0.key == item.itemID }
        }
    }

    @ViewBuilder
    private func tile(_ item: PinnedItem) -> some View {
        switch item.kind {
        case .album:
            if let album = model.index.albums.first(where: { $0.id == item.itemID }) {
                NavigationLink {
                    AlbumView(album: album)
                } label: {
                    AlbumTile(album: album, width: 150)
                }
                .buttonStyle(.plain)
            }
        case .playlist:
            if let playlist = model.index.playlists.first(where: { $0.key == item.itemID }) {
                NavigationLink {
                    PlaylistView(playlist: playlist)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        CoverView(thumb: playlist.tracks.first?.thumb, title: playlist.title)
                        Text(playlist.title)
                            .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                            .lineLimit(1)
                        Text(playlist.tracks.count == 1 ? "1 song" : "\(playlist.tracks.count) songs")
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                    }
                    .frame(width: 150)
                }
                .buttonStyle(.plain)
            }
        case .artist:
            if let artist = model.index.artists.first(where: { $0.name == item.itemID }) {
                NavigationLink {
                    ArtistView(artist: artist)
                } label: {
                    VStack(spacing: 6) {
                        CoverView(thumb: artist.thumb, title: artist.name)
                            .clipShape(Circle())
                            .frame(width: 100)
                        Text(artist.name)
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .lineLimit(1)
                            .frame(width: 100)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// "Continue listening": the song that is playing (or last played), else the newest album.
// It watches the player itself, so the rest of Home is not redrawn when a song changes.
private struct ContinueHero: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @AppStorage("lastAlbumID") private var lastAlbumID = ""

    private func find(_ id: String) -> Album? {
        model.index.recentlyAdded.first { $0.id == id } ?? model.index.albums.first { $0.id == id }
    }

    private var album: Album? {
        if let track = player.currentTrack, let found = find(track.albumID) { return found }
        if !lastAlbumID.isEmpty, let found = find(lastAlbumID) { return found }
        return model.index.recentlyAdded.first
    }

    var body: some View {
        if let album = album {
            CoverTintReader(thumb: album.thumb, title: album.title) { tint in
                card(album: album, tint: tint)
            }
            .onChange(of: player.currentTrack?.key) {
                if let track = player.currentTrack { lastAlbumID = track.albumID }
            }
        }
    }

    private func card(album: Album, tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        let track = player.currentTrack
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                CoverView(thumb: album.thumb, title: album.title, pixels: 300, corner: Velvet.Shape.cover,
                          motion: MotionAlbum(album: album))
                    .frame(width: 108)
                    .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                VStack(alignment: .leading, spacing: 5) {
                    Text("CONTINUE LISTENING")
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                    Text(track?.title ?? album.title)
                        .font(Velvet.Font.serif(24, relativeTo: .title2))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(2)
                        .accessibilityIdentifier("heroTitle")
                    Text(track?.shownArtist ?? album.artist)
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(accent)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button(action: playTapped(album)) {
                    pillLabel(player.isPlaying ? "Pause" : "Play", icon: player.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(VelvetPillStyle(filled: true))
                .accessibilityIdentifier("heroPlay")
                Button(action: { player.playShuffled(tracks: album.tracks) }) {
                    pillLabel("Shuffle", icon: "shuffle")
                }
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("heroShuffle")
                Button(action: skipTapped(album)) {
                    Image(systemName: "forward.fill")
                }
                .accessibilityLabel("Skip")
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("heroSkip")
            }
        }
        .padding(18)
        .background(HeroBackground(tint: tint))
    }

    private func pillLabel(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
    }

    private func playTapped(_ album: Album) -> () -> Void {
        return {
            if player.hasSong {
                player.togglePlayPause()
            } else {
                player.play(tracks: album.tracks, from: 0, shuffle: false)
            }
        }
    }

    private func skipTapped(_ album: Album) -> () -> Void {
        return {
            if player.hasSong {
                player.next()
            } else {
                player.play(tracks: album.tracks, from: min(1, album.tracks.count - 1), shuffle: false)
            }
        }
    }
}

// MARK: Albums

// When the last pinch moved. A plain class, so a pinch does not redraw the grid on every frame.
@MainActor
private final class PinchClock {
    var last = Date.distantPast
    var isRecent: Bool { Date.now.timeIntervalSince(last) < 0.6 }
}

struct AlbumsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var path: [PageRoute]
    // How many albums sit side by side: 2, 3 or 4. Pinch to change; saved.
    @AppStorage(QuickWinKeys.gridColumns) private var savedColumns = 2
    @State private var pinch = PinchClock()
    @EnvironmentObject private var downloads: DownloadsModel
    // The saved sort and filter choices ("" / 0 mean none).
    @AppStorage(LibrarySortKeys.albumSort) private var sortRaw = AlbumSort.title.rawValue
    @AppStorage(LibrarySortKeys.albumGenre) private var genreRaw = ""
    @AppStorage(LibrarySortKeys.albumDecade) private var decadeRaw = 0
    @AppStorage(LibrarySortKeys.albumDownloaded) private var downloadedOnly = false
    // The last finished result, kept on screen while a new one is worked out.
    @State private var shown: [Album]?
    @State private var genres: [String] = []
    @State private var decades: [Int] = []

    private var sort: AlbumSort { AlbumSort(rawValue: sortRaw) ?? .title }
    private var filter: AlbumFilter {
        AlbumFilter(genre: genreRaw.isEmpty ? nil : genreRaw, decade: decadeRaw == 0 ? nil : decadeRaw,
                    downloadedOnly: downloadedOnly)
    }

    // Everything that should trigger a new sort: the choices and the library.
    private struct WorkKey: Hashable {
        let sort: String, genre: String, decade: Int, downloaded: Bool
        let albums: Int, songs: Int, downloadRevision: Int
    }
    private var workKey: WorkKey {
        WorkKey(sort: sortRaw, genre: genreRaw, decade: decadeRaw, downloaded: downloadedOnly,
                albums: model.index.albums.count, songs: model.index.tracks.count,
                downloadRevision: downloadedOnly ? downloads.revision : 0)
    }

    // Sorts and filters off the main thread; the old list stays until the new one is ready.
    private func refresh() async {
        let all = model.index.albums
        let (sort, filter) = (self.sort, self.filter)
        let keys: Set<String> = filter.downloadedOnly
            ? Set(downloads.groups.filter { $0.kind == .album }.map { $0.key }) : []
        let result = await Task.detached(priority: .userInitiated) { () -> ([Album], [String], [Int]) in
            // The default (A to Z, no filter) is the library's own order, exactly as before.
            let list = (sort == .title && !filter.isActive)
                ? all : LibrarySort.sort(LibrarySort.filter(all, by: filter, downloaded: keys), by: sort)
            return (list, LibrarySort.genres(in: all), LibrarySort.decades(in: all))
        }.value
        if Task.isCancelled { return }
        shown = result.0
        genres = result.1
        decades = result.2
    }

    private func clearFilters() {
        genreRaw = ""
        decadeRaw = 0
        downloadedOnly = false
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: $sortRaw) {
                ForEach(AlbumSort.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.inline)
            Menu("Genre") {
                Picker("Genre", selection: $genreRaw) {
                    Text("Any").tag("")
                    ForEach(genres, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Menu("Decade") {
                Picker("Decade", selection: $decadeRaw) {
                    Text("Any").tag(0)
                    ForEach(decades, id: \.self) { Text(LibrarySort.decadeLabel($0)).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Toggle("Downloaded only", isOn: $downloadedOnly)
            if filter.isActive {
                Button("Clear filters", role: .destructive) { clearFilters() }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down.circle")
        }
        .accessibilityIdentifier("albumSortMenu")
    }

    private var columnCount: Int { min(max(savedColumns, 2), 4) }

    // Smaller titles when there are more across, so they stay on one line.
    private var titleSize: CGFloat { columnCount == 2 ? 15 : (columnCount == 3 ? 13 : 11) }
    private var artistSize: CGFloat { columnCount == 2 ? 12 : (columnCount == 3 ? 11 : 10) }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: columnCount)
        return NavigationStack(path: $path) {
            ScrollView {
                StatusLine()
                if filter.isActive {
                    HStack {
                        Text("Filtered: \(filter.summary)")
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                            .accessibilityIdentifier("albumFilterLabel")
                        Spacer()
                        Button { clearFilters() } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Clear filters")
                            .accessibilityIdentifier("albumFilterClear")
                    }
                    .padding(.horizontal)
                }
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(shown ?? model.index.albums) { album in
                        // A button, not a link: letting go of a pinch must not open the album under a finger.
                        Button {
                            if !pinch.isRecent { path.append(.album(album.id)) }
                        } label: {
                            AlbumTile(album: album, titleSize: titleSize, artistSize: artistSize)
                        }
                        .buttonStyle(.plain)
                        .pinMenu(.album, id: album.id)
                        .accessibilityIdentifier("albumCell")
                    }
                }
                .padding()
            }
            .velvetPlayerWash()
            // Pinch out: fewer across (bigger covers). Pinch in: more across.
            .simultaneousGesture(
                MagnifyGesture().onChanged { _ in pinch.last = .now }.onEnded { value in
                    pinch.last = .now
                    let change = value.magnification > 1.15 ? -1 : (value.magnification < 0.87 ? 1 : 0)
                    guard change != 0 else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        savedColumns = min(max(columnCount + change, 2), 4)
                    }
                }
            )
            .navigationTitle("Albums")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { sortMenu } }
            .task(id: workKey) { await refresh() }
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
        }
        .undoBanner()
    }
}

// One album: a hero card in the cover's colour, then the songs as card rows.
struct AlbumView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var downloads: DownloadsModel
    let album: Album

    private var details: String {
        var parts: [String] = []
        if let year = album.year { parts.append("\(year)") }
        parts.append(album.tracks.count == 1 ? "1 song" : "\(album.tracks.count) songs")
        parts.append(Format.duration(ms: album.durationMs))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        CoverTintReader(thumb: album.thumb, title: album.title) { tint in
            page(tint: tint)
        }
    }

    private func page(tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return ScrollView {
            VStack(spacing: 20) {
                HStack {
                    VelvetBackPill()
                    Spacer()
                }
                .padding(.horizontal, 20)

                VStack(spacing: 8) {
                    CoverView(thumb: album.thumb, title: album.title, pixels: 600, corner: Velvet.Shape.cover,
                              motion: MotionAlbum(album: album), motionIdSuffix: ".header")
                        .frame(width: 220)
                        .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                        .padding(.bottom, 12)
                    Text(album.title)
                        .font(Velvet.Font.albumTitle)
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("albumTitle")
                    Text(album.artist)
                        .font(Velvet.Font.semibold(17, relativeTo: .headline))
                        .foregroundColor(accent)
                    Text(details.uppercased())
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                    HStack(spacing: 10) {
                        Button(action: { player.play(tracks: album.tracks, from: 0, shuffle: false) }) {
                            Label("Play", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: true))
                        .accessibilityIdentifier("albumPlay")
                        Button(action: { player.playShuffled(tracks: album.tracks) }) {
                            Label("Shuffle", systemImage: "shuffle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityIdentifier("albumShuffle")
                        DownloadButton(kind: .album, key: album.id, start: { downloads.downloadAlbum(album) })
                    }
                    .padding(.top, 10)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(HeroBackground(tint: tint))
                .padding(.horizontal, 16)

                LazyVStack(spacing: 4) {
                    ForEach(Array(album.tracks.indices), id: \.self) { index in
                        CardTrackRow(queue: album.tracks, index: index, showNumber: true, accent: accent)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .velvetBackground(tint)
        .tint(accent)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}

// MARK: Artists

private struct ArtistKey: Hashable {
    let sort: String, artists: Int, songs: Int
}

struct ArtistsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var path: [PageRoute]
    @AppStorage(LibrarySortKeys.artistSort) private var sortRaw = ArtistSort.name.rawValue
    // The last finished result, kept on screen while a new one is worked out.
    @State private var shown: [Artist]?

    private var sort: ArtistSort { ArtistSort(rawValue: sortRaw) ?? .name }

    // Sorts off the main thread; the old list stays until the new one is ready.
    private func refresh() async {
        let all = model.index.artists
        let sort = self.sort
        // The default (by name) is the library's own order, exactly as before.
        let result = await Task.detached(priority: .userInitiated) {
            sort == .name ? all : LibrarySort.sort(all, by: sort)
        }.value
        if Task.isCancelled { return }
        shown = result
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                StatusLine()
                ForEach(shown ?? model.index.artists) { artist in
                    NavigationLink {
                        ArtistView(artist: artist)
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(thumb: artist.thumb, title: artist.name, pixels: 150)
                                .clipShape(Circle())
                                .frame(width: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name)
                                Text(artist.albums.count == 1 ? "1 album" : "\(artist.albums.count) albums")
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                        }
                    }
                    .velvetRow()
                    .pinMenu(.artist, id: artist.name)
                    .accessibilityIdentifier("artistCell")
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Artists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortRaw) {
                            ForEach(ArtistSort.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                    }
                    .accessibilityIdentifier("artistSortMenu")
                }
            }
            .task(id: ArtistKey(sort: sortRaw, artists: model.index.artists.count, songs: model.index.tracks.count)) {
                await refresh()
            }
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
        }
        .undoBanner()
    }
}

// One artist: a hero in the colour of their newest release, top songs, discography
// and the albums they guest on.
struct ArtistView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    let artist: Artist
    @State private var appearsOn: [Album] = []

    // The five most played songs; with no plays yet, the first five in album order.
    private func topSongs(_ songs: [Track]) -> [Int] {
        let order = Array(songs.indices)
        guard songs.contains(where: { listening.playCount($0) > 0 }) else { return Array(order.prefix(5)) }
        let sorted = order.sorted { a, b in
            let ca = listening.playCount(songs[a]), cb = listening.playCount(songs[b])
            return ca != cb ? ca > cb : a < b
        }
        return Array(sorted.prefix(5))
    }

    // The newest release: the latest year (albums are listed oldest first).
    private var newest: Album? {
        artist.albums.enumerated().max { a, b in
            let (ya, yb) = (a.element.year ?? 0, b.element.year ?? 0)
            return ya != yb ? ya < yb : a.offset < b.offset
        }?.element
    }

    var body: some View {
        // Plex gives no artist portrait here, so the newest cover stands in for it.
        let portrait = newest ?? artist.albums.first
        CoverTintReader(thumb: portrait?.thumb, title: portrait?.title ?? artist.name) { tint in
            page(tint: tint, portrait: portrait)
        }
        .task(id: artist.id) {
            let name = LibraryIndex.fold(artist.name)
            let albums = model.index.albums
            appearsOn = await Task.detached(priority: .utility) {
                Array(albums.filter { album in
                    LibraryIndex.fold(album.artist) != name
                        && album.tracks.contains { LibraryIndex.fold($0.trackArtist).contains(name) }
                }.prefix(12))
            }.value
        }
    }

    private func page(tint: RGBColor?, portrait: Album?) -> some View {
        let accent = Velvet.Color.accent(tint)
        let songs = artist.tracks
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    VelvetBackPill()
                    Spacer()
                }
                .padding(.horizontal, 20)

                VStack(spacing: 8) {
                    CoverView(thumb: portrait?.thumb, title: portrait?.title ?? artist.name,
                              pixels: 600, corner: 28)
                        .frame(width: 170)
                        .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                        .padding(.bottom, 12)
                    Text("ARTIST")
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                    Text(artist.name)
                        .font(Velvet.Font.serif(40, relativeTo: .largeTitle))
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("artistName")
                    Text("\(artist.albums.count) albums · \(songs.count) songs")
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(accent)
                        .accessibilityIdentifier("artistSummary")
                    HStack(spacing: 10) {
                        Button(action: { player.play(tracks: songs, from: 0, shuffle: false) }) {
                            Label("Play", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: true))
                        .accessibilityIdentifier("artistPlay")
                        Button(action: { player.playShuffled(tracks: songs) }) {
                            Label("Shuffle", systemImage: "shuffle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityIdentifier("artistShuffle")
                    }
                    .padding(.top, 10)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(HeroBackground(tint: tint))
                .padding(.horizontal, 16)

                // "Top" means most played (Plex's count plus plays since); the first five when none.
                if !songs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        VelvetSectionTitle("Top songs")
                        LazyVStack(spacing: 4) {
                            ForEach(topSongs(songs), id: \.self) { index in
                                CardTrackRow(queue: songs, index: index, accent: accent, showPlays: true)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                albumShelf("Discography", albums: Array(artist.albums.reversed()))
                if !appearsOn.isEmpty {
                    albumShelf("Appears on", albums: appearsOn)
                }
            }
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .velvetBackground(tint)
        .tint(accent)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    private func albumShelf(_ title: String, albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink {
                            AlbumView(album: album)
                        } label: {
                            AlbumTile(album: album, width: 150)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

// MARK: Search

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var recents = RecentSearches()

    // Remembers the words in the field (called when the user submits or taps a result).
    private func remember(_ text: String) {
        recents.add(text)
        recents.save()
    }

    var body: some View {
        let results = model.index.search(query)
        return NavigationStack {
            List {
                TextField("Artists, albums, songs", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { remember(query) }
                    .accessibilityIdentifier("searchField")

                if query.isEmpty && !recents.items.isEmpty {
                    Section {
                        ForEach(recents.items, id: \.self) { text in
                            HStack {
                                Button(action: {
                                    query = text
                                    remember(text)
                                }) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .foregroundColor(Velvet.Color.muted)
                                        Text(text).lineLimit(1)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("recentSearch")
                                Button(action: {
                                    recents.remove(text)
                                    recents.save()
                                }) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(Velvet.Color.muted)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(text)")
                                .accessibilityIdentifier("recentRemove")
                            }
                        }
                    } header: {
                        HStack {
                            Text("Recent searches")
                            Spacer()
                            Button("Clear") {
                                recents.clear()
                                recents.save()
                            }
                            .accessibilityIdentifier("recentClear")
                        }
                    }
                }

                if !query.isEmpty && results.isEmpty {
                    Text("Nothing found.")
                        .foregroundColor(Velvet.Color.muted)
                }
                if !results.artists.isEmpty {
                    Section {
                        ForEach(results.artists) { artist in
                            NavigationLink(artist.name) { ArtistView(artist: artist) }
                                .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        }
                    } header: {
                        Text("Artists")
                    }
                }
                if !results.albums.isEmpty {
                    Section {
                        ForEach(results.albums) { album in
                            NavigationLink {
                                AlbumView(album: album)
                            } label: {
                                HStack(spacing: 12) {
                                    CoverView(thumb: album.thumb, title: album.title, pixels: 150, corner: 6,
                                              motion: MotionAlbum(album: album))
                                        .frame(width: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.title)
                                        Text(album.artist)
                                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                                            .foregroundColor(Velvet.Color.muted)
                                    }
                                }
                            }
                            .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        }
                    } header: {
                        Text("Albums")
                    }
                }
                if !results.tracks.isEmpty {
                    Section {
                        ForEach(Array(results.tracks.indices), id: \.self) { index in
                            PlayableRow(queue: results.tracks, index: index)
                                .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        }
                    } header: {
                        Text("Songs")
                    }
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Search")
            .onAppear { recents = RecentSearches.load() }
        }
        .undoBanner()
    }
}
