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
    var detail: String?       // an extra small line under the subtitle (search: traits or a lyric line)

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
                if let detail, !detail.isEmpty {
                    Text(detail)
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
            FireBadge(track: track)   // Batch 9a: hot on the server lately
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
    var detail: String?       // an extra small line (search results)

    var body: some View {
        // The list can change under a row for a moment; a row past the end shows nothing.
        if queue.indices.contains(index) {
            let track = queue[index]
            Button(action: { player.play(tracks: queue, from: index) }) {
                HStack {
                    TrackRow(track: track, showNumber: showNumber, detail: detail)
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
        Button(action: { SettingsOpenTiming.tapped(); showing = true }) {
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
    @State private var reviewYear: YearPick?
    @State private var showSettings = false   // opened by a look's own settings button
    @EnvironmentObject private var tone: TonePlayer
    @Binding var path: [PageRoute]

    // The year the review sheet was opened for.
    struct YearPick: Identifiable {
        let year: Int
        var id: Int { year }
    }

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
            // Looks as themes: today's scroll content unless the look for the playing era is built.
            SkinHomeRoute(openAlbum: { path.append(.album($0)) },
                          openSearch: { AppServices.router.openSearch = true },
                          openSettings: { showSettings = true },
                          openNowPlaying: { AppServices.router.openNowPlaying = true },
                          openLibrary: { AppServices.router.openLibrary = true },
                          openMadeForYou: { path.append(.madeForYou) }) { classicHome }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(model)
                    .environmentObject(tone)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
            .refreshable {
                await model.refreshNow()
            }
            .task(id: model.index.tracks.count) {
                picks = HomeView.pickSongs(from: model.index.tracks)
                mixes.refreshIfDue()
            }
            // The milestone banner and the year card need the facts (cached, worked out off the main thread).
            .task(id: listening.historyVersion) { await listening.refreshStats() }
            .sheet(item: $reviewYear) { pick in
                NavigationStack { YearReviewView(year: pick.year) }
                    .environmentObject(model)
                    .environmentObject(listening)
            }
        }
        .undoBanner()
    }

    // Today's Home scroll content, unchanged.
    private var classicHome: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    StatusLine()
                        .padding(.horizontal, 20)

                    if let milestone = listening.newMilestone {
                        MilestoneBanner(milestone: milestone,
                                        open: { listening.dismissMilestone(); showStats = true },
                                        dismiss: { listening.dismissMilestone() })
                    }

                    PinnedShelf()

                    ContinueHero()
                        .padding(.horizontal, 16)

                    DownloadsEntry()
                        .padding(.horizontal, 16)

                    PartyEntry()
                        .padding(.horizontal, 16)

                    MadeForYouShelf()
                    ReleaseRadarShelf()
                    BuildSetEntry()
                    YourWeekCard(open: { showStats = true })
                    if let year = ListeningFacts.reviewSeason(now: Date(), calendar: .current),
                       listening.reviewYears.contains(year) {
                        YearReviewCard(year: year, open: { reviewYear = YearPick(year: year) })
                    }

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

                    HomeShelves()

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
                                        .accessibilityIdentifier("homeArtistTile")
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
            if let album = model.index.album(id: item.itemID) {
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
    @State private var showShelf = false

    private var sort: AlbumSort { AlbumSort(rawValue: sortRaw) ?? .title }
    private var filter: AlbumFilter {
        AlbumFilter(genre: genreRaw.isEmpty ? nil : genreRaw, decade: decadeRaw == 0 ? nil : decadeRaw,
                    downloadedOnly: downloadedOnly)
    }

    // Everything that should trigger a new sort: the choices and the library.
    private struct WorkKey: Hashable {
        let sort: String, genre: String, decade: Int, downloaded: Bool
        let albums: Int, songs: Int, plays: Int, downloadRevision: Int
    }
    private var workKey: WorkKey {
        WorkKey(sort: sortRaw, genre: genreRaw, decade: decadeRaw, downloaded: downloadedOnly,
                albums: model.index.albums.count, songs: model.index.tracks.count,
                plays: sort == .mostPlayed ? model.index.playsStamp : 0,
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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // Opens the AR album shelf (full screen).
                    Button { showShelf = true } label: { Label("Shelf", systemImage: "cube") }
                        .accessibilityIdentifier("arShelfButton")
                }
                ToolbarItem(placement: .topBarTrailing) { sortMenu }
            }
            .fullScreenCover(isPresented: $showShelf) { ARShelfView() }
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
    @Environment(\.dismiss) private var dismiss
    let album: Album

    private var details: String {
        var parts: [String] = []
        if let year = album.year { parts.append("\(year)") }
        parts.append(album.tracks.count == 1 ? "1 song" : "\(album.tracks.count) songs")
        parts.append(Format.duration(ms: album.durationMs))
        return parts.joined(separator: " · ")
    }

    // Looks as themes: today's page when the look for this album's era is classic, else the look's page.
    var body: some View {
        SkinAlbumRoute(album: album, back: { dismiss() }) { classicBody }
    }

    // Today's page, unchanged.
    private var classicBody: some View {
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

                // Your art: the album's banner above the header card, if it has one.
                WithArtEntry(album: album.title, artist: album.artist) { entry in
                    if let banner = entry?.banner, ArtBannerView.hasContent(banner) {
                        ArtBannerView(banner: banner)
                            .padding(.horizontal, 16)
                    }
                }

                VStack(spacing: 8) {
                    AltCoverFrame(albumKey: album.id) {   // Batch 9a: alternate covers take turns
                        CoverView(thumb: album.thumb, title: album.title, pixels: 600, corner: Velvet.Shape.cover,
                                  motion: MotionAlbum(album: album), motionIdSuffix: ".header")
                    }
                        .frame(width: 220)
                        .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                        .padding(.bottom, 12)
                    // Your art: the name logo stands in for the title text (the title stays its label).
                    WithArtEntry(album: album.title, artist: album.artist) { entry in
                        if let logo = entry?.logo, ArtLogoView.asset(logo, videoAllowed: true) != nil {
                            ArtLogoView(logo: logo, title: album.title)
                        } else {
                            Text(album.title)
                                .font(Velvet.Font.albumTitle)
                                .foregroundColor(Velvet.Color.text)
                                .multilineTextAlignment(.center)
                                .accessibilityIdentifier("albumTitle")
                        }
                    }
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
                            // With the alternate covers button the row is tight: just the icon if the word won't fit.
                            ViewThatFits(in: .horizontal) {
                                Label("Shuffle", systemImage: "shuffle")
                                Image(systemName: "shuffle")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityLabel("Shuffle")
                        .accessibilityIdentifier("albumShuffle")
                        DownloadButton(kind: .album, key: album.id, start: { downloads.downloadAlbum(album) })
                        AltCoversButton(album: album)
                    }
                    .padding(.top, 10)
                    StoryPlayRow(album: album)   // Batch 9e: "Play as a story"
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
    let sort: String, artists: Int, songs: Int, plays: Int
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
            .task(id: ArtistKey(sort: sortRaw, artists: model.index.artists.count, songs: model.index.tracks.count,
                                   plays: sort == .mostPlayed ? model.index.playsStamp : 0)) {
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
    @State private var listeningFacts: ArtistListening?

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
        .task(id: "\(artist.id)|\(listening.historyVersion)") {
            listeningFacts = await listening.artistListening(artist.name)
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

                // Your art: the newest album's banner, if it has one.
                if let newestAlbum = newest {
                    WithArtEntry(album: newestAlbum.title, artist: newestAlbum.artist) { entry in
                        if let banner = entry?.banner, ArtBannerView.hasContent(banner) {
                            ArtBannerView(banner: banner)
                                .padding(.horizontal, 16)
                        }
                    }
                }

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

                TrackerLinks(artist: artist.name)   // Batch 9a: the artist's leak trackers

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

                yourListening(songs: songs, accent: accent)

                albumShelf("Discography", albums: Array(artist.albums.reversed()))
                if !appearsOn.isEmpty {
                    albumShelf("Appears on", albums: appearsOn)
                }

                ArtistExtrasSection(artist: artist)   // Batch 9a: fan count and "Fans also like"
                ArtistVideosSection(artist: artist)
            }
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .velvetBackground(tint)
        .tint(accent)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    // "Your listening": plays, time, rank, first and last heard, top song and a 12-month chart.
    // Hidden when the artist was never played.
    @ViewBuilder
    private func yourListening(songs: [Track], accent: Color) -> some View {
        if let facts = listeningFacts, facts.plays > 0 {
            VStack(alignment: .leading, spacing: 12) {
                VelvetSectionTitle("Your listening")
                VStack(alignment: .leading, spacing: 10) {
                    factRow("Plays", "\(facts.plays)")
                    factRow("Time", StatsMath.timeText(seconds: facts.seconds))
                    if let rank = facts.rank { factRow("Rank", "#\(rank) of your artists") }
                    if let first = facts.firstHeard { factRow("First heard", first.dateText, text: first.sentence) }
                    if let last = facts.lastPlayed {
                        let when = Date(timeIntervalSince1970: Double(last))
                        factRow("Last played", RelativeDateTimeFormatter().localizedString(for: when, relativeTo: Date()))
                    }
                    if let top = facts.topSong {
                        let index = songs.firstIndex { $0.key == top.id }
                        Button {
                            if let index { player.play(tracks: songs, from: index, shuffle: false) }
                        } label: {
                            factRow("Most played song",
                                    (songs.first { $0.key == top.id }?.title ?? "Unknown song") + " · \(top.plays)")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("artistTopSong")
                    }
                    MonthBars(values: facts.months, labels: monthLetters(), highlight: 11)
                        .frame(height: 90)
                        .padding(.top, 4)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .velvetCard()
                .padding(.horizontal, 16)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("artistListening")
        }
    }

    private func factRow(_ title: String, _ value: String, text: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Velvet.Font.medium(15, relativeTo: .body)).foregroundColor(Velvet.Color.muted)
            Spacer()
            Text(value).font(Velvet.Font.semibold(15, relativeTo: .body)).foregroundColor(Velvet.Color.text)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text ?? "\(title) \(value)")
    }

    // Month initials for the last 12 months, oldest first (the last one is this month).
    private func monthLetters() -> [String] {
        let calendar = Calendar.current
        let symbols = calendar.shortMonthSymbols
        let now = calendar.component(.month, from: Date())
        return (0..<12).map { symbols[((now - 1 - (11 - $0)) % 12 + 12) % 12] }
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

// Which key chip is picked on the Search screen.
enum SearchKeyPick: Hashable {
    case fitsNow          // fits the song that is playing
    case key(Int)         // one key, 0...23
}

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var account: GufyAccountModel
    @StateObject private var serverLyrics = ServerLyricsLoader()
    @ObservedObject private var traitsStore = TraitsStore.shared
    @State private var query = ""
    @State private var recents = RecentSearches()
    @State private var tempo: TempoBand?
    @State private var keyPick: SearchKeyPick?
    @State private var mood: Mood?
    @State private var results = SearchResults()
    @State private var filtered: [Track] = []          // songs that pass the chips (when a chip is set)
    @State private var filteredTotal = 0
    @State private var filterDetails: [String: String] = [:]   // song key -> "8A · 124 BPM · Chill"
    @State private var lyricTracks: [Track] = []
    @State private var lyricLines: [String: String] = [:]      // song key -> the lyric line that matched

    // Everything that changes what the screen shows; any change starts a new (debounced) search.
    private struct Request: Equatable {
        var query: String
        var tempo: TempoBand?
        var keyPick: SearchKeyPick?
        var mood: Mood?
        var playingKey: Int?
    }

    // The key of the song that is playing (nil when nothing plays or its key is unknown).
    private var playingKey: Int? {
        guard let track = player.currentTrack else { return nil }
        return traitsStore.traits(for: track)?.key
    }

    private var request: Request {
        Request(query: query, tempo: tempo, keyPick: keyPick, mood: mood, playingKey: playingKey)
    }

    private var filterOn: Bool { tempo != nil || keyPick != nil || mood != nil }

    // The chips are dimmed until the server's song analysis has reached the phone.
    private var traitsMissing: Bool { !traitsStore.fake && traitsStore.known == 0 }

    // Remembers the words in the field (called when the user submits or taps a result).
    private func remember(_ text: String) {
        recents.add(text)
        recents.save()
    }

    // The result of one search, worked out off the main thread.
    private struct Worked {
        var results = SearchResults()
        var filtered: [Track] = []
        var total = 0
        var lyricTracks: [Track] = []
        var lyricLines: [String: String] = [:]
    }

    private func clearResults() {
        results = SearchResults()
        filtered = []
        filteredTotal = 0
        filterDetails = [:]
        lyricTracks = []
        lyricLines = [:]
    }

    // Waits a moment (so typing is not searched letter by letter), then searches.
    private func run(_ request: Request) async {
        let text = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtering = request.tempo != nil || request.keyPick != nil || request.mood != nil
        if text.isEmpty && !filtering {
            clearResults()
            return
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        if Task.isCancelled { return }

        // Read what lives on the main thread, then do the heavy part elsewhere.
        let index = model.index
        let fake = model.isFake
        var fitsKey: Int?
        var exactKey: Int?
        var impossible = false           // "fits now playing" with no known playing key matches nothing
        switch request.keyPick {
        case .fitsNow:
            fitsKey = request.playingKey
            impossible = fitsKey == nil
        case .key(let k):
            exactKey = k
        case nil:
            break
        }
        var items: [(track: Track, traits: SongTraits?)] = []
        if filtering && !impossible {
            items = index.tracks.map { (track: $0, traits: TraitsStore.shared.traits(for: $0)) }
        }
        let tempo = request.tempo
        let mood = request.mood
        let fits = fitsKey
        let exact = exactKey
        let pickedItems = items

        let worked = await Task.detached(priority: .userInitiated) { () -> Worked in
            var out = Worked()
            if filtering {
                let picked = TraitFilter.select(pickedItems, text: text, tempo: tempo, key: exact, fitsKey: fits, mood: mood)
                out.filtered = picked.tracks
                out.total = picked.total
                return out
            }
            out.results = index.search(text)
            // Lyrics: only those already saved on the phone (the fake ones in -FakePlex).
            let keys = index.tracks.map { $0.key }
            let lyricIndex = fake
                ? LyricIndex.fake(trackKeys: keys)
                : LyricsStore(folder: LyricsStore.defaultFolder()).searchIndex(rebuildFor: keys)
            let hits = lyricIndex.search(text)
            if !hits.isEmpty {
                let wanted = Set(hits.map { $0.trackKey })
                var found: [Track] = []
                for track in index.tracks where wanted.contains(track.key) { found.append(track) }
                out.lyricTracks = found.sorted { LibraryIndex.fold($0.title) < LibraryIndex.fold($1.title) }
                for hit in hits { out.lyricLines[hit.trackKey] = "\u{201C}\(hit.line)\u{201D}" }
            }
            return out
        }.value
        if Task.isCancelled { return }

        results = worked.results
        filtered = worked.filtered
        filteredTotal = worked.total
        lyricTracks = worked.lyricTracks
        lyricLines = worked.lyricLines
        var details: [String: String] = [:]
        for track in worked.filtered {
            if let traits = TraitsStore.shared.traits(for: track) { details[track.key] = TraitFilter.detailLine(traits) }
        }
        filterDetails = details
        SpeedProbe.shared?.searchShown(text, songs: worked.results.tracks.count, albums: worked.results.albums.count,
                                       artists: worked.results.artists.count, lyrics: worked.lyricTracks.count)
    }

    // A rounded pill that opens a menu.
    private func chip(_ title: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
        }
        .font(Velvet.Font.medium(13, relativeTo: .caption))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule().fill(on ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.18)))
        .foregroundColor(.primary)
    }

    private var keyTitle: String {
        switch keyPick {
        case nil: return "Key"
        case .fitsNow: return "Key: fits now playing"
        case .key(let k): return "Key: \(SongTraits.camelot(key: k)) \u{00B7} \(SongTraits.keyName(key: k))"
        }
    }

    private var chips: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Any tempo") { tempo = nil }
                        ForEach(TempoBand.allCases) { band in
                            Button(band.title) { tempo = band }
                        }
                    } label: { chip(tempo.map { "Tempo: \($0.title)" } ?? "Tempo", on: tempo != nil) }
                    .accessibilityIdentifier("chipTempo")

                    Menu {
                        Button("Any key") { keyPick = nil }
                        Button("Fits now playing") { keyPick = .fitsNow }
                            .disabled(playingKey == nil)
                        ForEach(TraitFilter.camelotKeys, id: \.self) { k in
                            Button("\(SongTraits.camelot(key: k)) \u{00B7} \(SongTraits.keyName(key: k))") { keyPick = .key(k) }
                        }
                    } label: { chip(keyTitle, on: keyPick != nil) }
                    .accessibilityIdentifier("chipKey")

                    Menu {
                        Button("Any mood") { mood = nil }
                        ForEach(Mood.allCases) { m in
                            Button(m.title) { mood = m }
                        }
                    } label: { chip(mood.map { "Mood: \($0.title)" } ?? "Mood", on: mood != nil) }
                    .accessibilityIdentifier("chipMood")
                }
            }
            .opacity(traitsMissing ? 0.45 : 1)
            if traitsMissing {
                Text("Tempo, key and mood need the Gufy server\u{2019}s song analysis.")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("chipsNeedAnalysis")
            }
        }
        .listRowSeparator(.hidden)
    }

    private var filterCountText: String {
        let word = filteredTotal == 1 ? "song" : "songs"
        if filteredTotal > filtered.count { return "\(filtered.count) of \(filteredTotal) \(word)" }
        return "\(filteredTotal) \(word)"
    }

    var body: some View {
        return NavigationStack {
            List {
                TextField("Artists, albums, songs", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { remember(query) }
                    .accessibilityIdentifier("searchField")

                chips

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

                if (!query.isEmpty || filterOn) && results.isEmpty && filtered.isEmpty && lyricTracks.isEmpty {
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
                if !filtered.isEmpty {
                    Section {
                        ForEach(Array(filtered.indices), id: \.self) { index in
                            PlayableRow(queue: filtered, index: index, detail: filterDetails[filtered[index].key])
                                .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        }
                    } header: {
                        Text(filterCountText).accessibilityIdentifier("searchFilterCount")
                    }
                }
                if !lyricTracks.isEmpty {
                    Section {
                        ForEach(Array(lyricTracks.indices), id: \.self) { index in
                            PlayableRow(queue: lyricTracks, index: index, detail: lyricLines[lyricTracks[index].key])
                                .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        }
                    } header: {
                        Text("Lyrics").accessibilityIdentifier("lyricsHeader")
                    } footer: {
                        Text("Searches lyrics you\u{2019}ve opened before.")
                            .footerText()
                    }
                }
                ServerLyricsSection(loader: serverLyrics, shownKeys: Set(lyricTracks.map(\.key)))
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Search")
            .onAppear { recents = RecentSearches.load() }
            .task(id: request) { await run(request) }
            .modifier(SpeedTyping(query: $query))
            .task(id: query) {
                await serverLyrics.search(query: query, shownKeys: Set(lyricTracks.map(\.key)), model: model, account: account)
            }
        }
        .undoBanner()
    }
}
