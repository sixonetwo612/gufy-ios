import SwiftUI

// Looks as themes: builds the three screen models from the app's real state (PlayerModel, ListeningModel,
// AppModel's library, ArtStore, SongInfoModel's song map) and hands them to a skin.
//
// Rules that must always hold:
// - The models follow the app live: a new song, play/pause, like, art arriving or "Your art" switched
//   off redraws the skin with no relaunch.
// - Actions do exactly what the classic screens do (same PlayerModel / ListeningModel calls).
// - `era.title` is the album's ArtEra.title when known, else the album title (used for "Look follows the era").
// - Classic is never drawn through a skin host: the routers below (and RootView's NowPlayingRoute)
//   draw today's views untouched when the look for the era is classic.

// MARK: pure mapping (unit-tested in SkinModelFactoryTests)

enum SkinModelFactory {
    /// The look the Home root screen is drawn in for the playing song (nothing playing = unknown era).
    /// The one place that decides it: SkinHomeRoute draws it, and the tab view hides the app's own tab bar
    /// and mini-player when it is not classic.
    @MainActor static func homeSkin(track: Track?, artOn: Bool, artStore: ArtStore) -> LookSkin {
        let art = artOn ? track.flatMap { artStore.album(album: $0.album, artist: $0.artist) } : nil
        return LookStore.shared.skin(forEra: track.map { eraTitle(album: $0.album, art: art) })
    }

    /// The era's title: the art's era title when it has a non-empty one, else the album title.
    /// The tracker era named like the album, from the trackers' copies in memory (TrackerStore.loadSavedEras fills
    /// them from disk), as facts for the looks; nil when no tracker has it. Same match as StoryModel.findEra.
    @MainActor static func trackerFacts(albumTitle: String) -> EraFacts? {
        let store = TrackerStore.shared
        for source in store.sources {
            let eras = store.eras(sheet: source.sheetID, gid: source.eraGid)
            if let era = AlbumStory.matchEra(albumTitle: albumTitle, eras: eras) { return TrackerFacts.era(era) }
        }
        return nil
    }

    static func eraTitle(album: String, art: ArtAlbum?) -> String {
        let named = art?.era?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return named.isEmpty ? album : named
    }

    /// One era as a skin sees it. `art` is dropped (nil) when "Your art" is off.
    static func era(album: String, artist: String, thumb: String?, art: ArtAlbum?, artOn: Bool,
                    tint: RGBColor? = nil) -> SkinEraArt {
        let shown = artOn ? art : nil
        return SkinEraArt(title: eraTitle(album: album, art: shown), albumTitle: album, artist: artist,
                          art: shown, thumb: thumb, tint: tint)
    }

    /// The Album.id a song belongs to (the same rule LibraryIndex groups songs by).
    static func albumID(of track: Track) -> String {
        track.albumKey.isEmpty ? "\(track.artist)|\(track.album)" : track.albumKey
    }

    /// A "FLAC 16-bit 44.1 kHz" style label from the song's file facts; nil when nothing is known.
    static func qualityLabel(of track: Track) -> String? {
        var parts: [String] = []
        let format = track.codec.isEmpty ? track.container : track.codec
        if !format.isEmpty { parts.append(format.uppercased()) }
        if let depth = track.bitDepth, depth > 0 { parts.append("\(depth)-bit") }
        if let rate = track.samplingRate, rate > 0 {
            let khz = Double(rate) / 1000
            parts.append((khz == khz.rounded() ? "\(Int(khz))" : String(format: "%.1f", khz)) + " kHz")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// A badge for the track's audio quality; nil for non-lossless formats.
    static func qualityBadge(of track: Track) -> String? {
        let format = (track.codec.isEmpty ? track.container : track.codec).lowercased()
        let losslessFormats = ["flac", "alac", "wav", "aiff", "aif", "pcm"]
        guard losslessFormats.contains(format) else { return nil }
        if (track.bitDepth ?? 0) > 16 || (track.samplingRate ?? 0) > 48000 {
            return "Hi-Res Lossless"
        }
        return "Lossless"
    }

    /// The position in a queue: "X of Y". Nil if the queue has fewer than 2 tracks or the index is out of range.
    static func queuePosition(index: Int, count: Int) -> String? {
        guard count >= 2, index >= 0, index < count else { return nil }
        return "\(index + 1) of \(count)"
    }

    /// The track's position in the album: "Track X of Y" or "Track X" if total is unknown.
    static func trackPosition(number: Int?, total: Int?) -> String? {
        guard let n = number, n > 0 else { return nil }
        if let m = total, m >= n {
            return "Track \(n) of \(m)"
        }
        return "Track \(n)"
    }

    /// One song as a skin sees it. The credit line is the song's artist (the library has no producer data).
    static func song(from track: Track, bpm: Double? = nil, quality: String? = nil) -> SkinSong {
        let split = SkinText.splitVersion(track.title)
        return SkinSong(id: track.key, title: split.title, version: split.version, credit: track.shownArtist,
                        artist: track.shownArtist, album: track.album,
                        duration: Double(track.durationMs ?? 0) / 1000, number: track.number, bpm: bpm,
                        quality: quality, year: track.year, thumb: track.thumb)
    }

    /// The album's fact lines: the songs-and-length line, then "Released 2026" when the year is known.
    static func albumFacts(songs: Int, totalSeconds: Double, year: Int?) -> [String] {
        var lines = [SkinText.albumFacts(songs: songs, totalSeconds: totalSeconds)]
        if let year = year { lines.append("Released \(year)") }
        return lines
    }

    /// Newest first: year descending (unknown year last), then addedAt descending, then title for a steady order.
    static func newestFirst(_ albums: [Album]) -> [Album] {
        albums.sorted { a, b in
            let ya = a.year ?? Int.min, yb = b.year ?? Int.min
            if ya != yb { return ya > yb }
            if a.addedAt != b.addedAt { return a.addedAt > b.addedAt }
            return a.title < b.title
        }
    }

    /// Home's eras, newest first. `art` looks up an album's art entry.
    static func homeEras(albums: [Album], playingAlbumID: String?, artOn: Bool,
                         art: (Album) -> ArtAlbum?) -> [HomeEra] {
        newestFirst(albums).map { album in
            HomeEra(id: album.id,
                    era: era(album: album.title, artist: album.artist, thumb: album.thumb, art: art(album), artOn: artOn),
                    songCount: album.tracks.count, year: album.year, isPlaying: album.id == playingAlbumID)
        }
    }

    /// The albums around one album in Home's order (newestFirst), for Now Playing's ribbons: the next older ones
    /// first, topped up with the next newer ones when there are too few. Returned farthest first, nearest last.
    /// Examples with newest-first [A, B, C, D] and count 2: A -> [C, B]; B -> [D, C]; C -> [B, D]; D -> [B, C];
    /// an unknown or nil id -> []; [A] alone -> [].
    static func neighbourAlbums(of id: String?, in albums: [Album], count: Int = 2) -> [Album] {
        let sorted = newestFirst(albums)
        guard let at = sorted.firstIndex(where: { $0.id == id }) else { return [] }
        let older = sorted[(at + 1)...].prefix(count)
        let newer = sorted[..<at].reversed().prefix(count - older.count)
        return (Array(older) + Array(newer)).reversed()
    }

    /// The booklet's covers, in page order (see SkinBooklet.covers). `art` is nil when "Your art" is off.
    static func bookletCovers(art: ArtAlbum?, own: [URL]) -> [SkinBookletCover] {
        var pages = [SkinBookletCover(id: "main", caption: "Cover", picture: .main)]
        if let era = art?.era?.image {
            pages.append(SkinBookletCover(id: "era", caption: "Era picture", picture: .art(era)))
        }
        for (i, alt) in (art?.altCovers ?? []).enumerated() {
            pages.append(SkinBookletCover(id: "alt-\(i)", caption: "Alternate cover \(i + 1)", picture: .art(alt)))
        }
        for (i, url) in own.enumerated() {
            pages.append(SkinBookletCover(id: "own-\(i)", caption: "Your picture \(i + 1)", picture: .file(url)))
        }
        return pages
    }

    /// The id of the playing song when it is one of the album's songs.
    static func playingID(current: Track?, in album: Album) -> String? {
        guard let current = current, album.tracks.contains(where: { $0.key == current.key }) else { return nil }
        return current.key
    }

    /// The artist whose name heads Home: the one with the most albums ("" for an empty library).
    static func mainArtist(_ artists: [Artist]) -> String {
        artists.max { $0.albums.count < $1.albums.count }?.name ?? ""
    }
}

// MARK: Now Playing

/// Gives `content` the live Now Playing model.
struct WithNowPlayingModel<Content: View>: View {
    var close: () -> Void = {}
    var openSwap: () -> Void = {}
    var openQueue: () -> Void = {}
    var openMore: () -> Void = {}
    var openAlbum: (String) -> Void = { _ in }
    let content: (NowPlayingScreenModel) -> Content

    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var library: AppModel
    @EnvironmentObject private var songInfo: SongInfoModel
    // Art arriving, or "Your art" switched, redraws the skin.
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault

    init(close: @escaping () -> Void = {}, openSwap: @escaping () -> Void = {},
         openQueue: @escaping () -> Void = {}, openMore: @escaping () -> Void = {},
         openAlbum: @escaping (String) -> Void = { _ in },
         @ViewBuilder content: @escaping (NowPlayingScreenModel) -> Content) {
        self.close = close; self.openSwap = openSwap; self.openQueue = openQueue; self.openMore = openMore
        self.openAlbum = openAlbum
        self.content = content
    }

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            content(model(track: track, tint: tint))
        }
    }

    private func model(track: Track?, tint: RGBColor?) -> NowPlayingScreenModel {
        var actions = SkinActions()
        actions.playPause = { [player] in player.togglePlayPause() }
        actions.next = { [player] in player.next() }
        actions.previous = { [player] in player.previous() }
        actions.seek = { [player] in player.seek(to: $0) }
        actions.toggleLike = { [listening, track] in if let track = track { listening.toggleLike(track) } }
        actions.close = close
        actions.openSwap = openSwap
        actions.openQueue = openQueue
        actions.openMore = openMore
        actions.openAlbum = openAlbum

        guard let track = track else {
            return NowPlayingScreenModel(song: nil, era: .sample, isPlaying: false, isLiked: false, levels: nil,
                                         elapsed: { 0 }, duration: 0, next: nil, actions: actions)
        }
        let era = SkinModelFactory.era(album: track.album, artist: track.artist, thumb: track.thumb,
                                       art: artStore.album(album: track.album, artist: track.artist),
                                       artOn: artOn, tint: tint)
        let upcoming = player.queue.upcoming.first?.track
        return NowPlayingScreenModel(
            song: SkinModelFactory.song(from: track, bpm: TraitsStore.shared.traits(for: track)?.bpm,
                                        quality: SkinModelFactory.qualityLabel(of: track)),
            era: era, isPlaying: player.isPlaying, isLiked: listening.isLiked(track), levels: shapeLevels(),
            elapsed: { [player] in player.elapsed() }, duration: player.duration,
            next: upcoming.map { SkinModelFactory.song(from: $0) }, actions: actions,
            neighbours: { [library, artStore, artOn] in
                let around = SkinModelFactory.neighbourAlbums(of: SkinModelFactory.albumID(of: track),
                                                              in: library.index.albums)
                return around.map { album in
                    HomeEra(id: album.id,
                            era: SkinModelFactory.era(album: album.title, artist: album.artist, thumb: album.thumb,
                                                      art: artStore.album(album: album.title, artist: album.artist),
                                                      artOn: artOn),
                            songCount: album.tracks.count, year: album.year, isPlaying: false)
                }
            },
            tracker: { SkinModelFactory.trackerFacts(albumTitle: track.album) },
            prepareTracker: { await TrackerStore.shared.loadSavedEras() },
            queuePosition: SkinModelFactory.queuePosition(index: player.queue.index, count: player.queue.items.count),
            queueCount: player.queue.items.count,
            queueIndex: player.queue.index,
            qualityBadge: SkinModelFactory.qualityBadge(of: track),
            trackTotal: library.index.albums.first { $0.id == SkinModelFactory.albumID(of: track) }?.tracks.count)
    }

    // The song-shape numbers, read the same way the classic bar reads them.
    private func shapeLevels() -> [Double]? {
        var map: SongMap?
        if case .ready(let found) = songInfo.status { map = found }
        let same = songInfo.loadedIdentity != nil && songInfo.loadedIdentity == player.currentSong?.identity
        return SongShape.levels(map: map, mapIsForThisSong: same, playerDuration: player.duration)
    }
}

// MARK: Album

/// Gives `content` the live model of one album page.
struct WithAlbumModel<Content: View>: View {
    let album: Album
    var back: (() -> Void)? = nil
    let content: (AlbumScreenModel) -> Content

    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault

    init(album: Album, back: (() -> Void)? = nil, @ViewBuilder content: @escaping (AlbumScreenModel) -> Content) {
        self.album = album; self.back = back; self.content = content
    }

    var body: some View {
        CoverTintReader(thumb: album.thumb, title: album.title) { tint in
            content(model(tint: tint))
        }
    }

    private func model(tint: RGBColor?) -> AlbumScreenModel {
        let tracks = album.tracks
        return AlbumScreenModel(
            albumID: album.id,
            era: SkinModelFactory.era(album: album.title, artist: album.artist, thumb: album.thumb,
                                      art: artStore.album(album: album.title, artist: album.artist),
                                      artOn: artOn, tint: tint),
            facts: SkinModelFactory.albumFacts(songs: tracks.count, totalSeconds: Double(album.durationMs) / 1000,
                                               year: album.year),
            tracks: tracks.map { SkinModelFactory.song(from: $0) },
            playingID: SkinModelFactory.playingID(current: player.currentTrack, in: album),
            isPlaying: player.isPlaying,
            play: { [player] in player.play(tracks: tracks, from: $0) },
            playAll: { [player] in player.play(tracks: tracks, from: 0, shuffle: false) },
            shuffle: { [player] in player.playShuffled(tracks: tracks) },
            back: back,
            booklet: { [album, artStore, artOn] in
                let covers = AltCoverStore.shared
                let era = StoryModel.findEra(album: album).era
                let timeline = era?.timeline.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return SkinBooklet(
                    covers: SkinModelFactory.bookletCovers(
                        art: artOn ? artStore.album(album: album.title, artist: album.artist) : nil,
                        own: covers.names(for: album.id).map { covers.url(for: $0) }),
                    story: BookletText.paragraphs(era?.story ?? ""),
                    timeline: timeline.isEmpty ? nil : timeline,
                    credits: BookletText.credits(tracks: album.tracks, albumArtist: album.artist,
                                                 eraSongs: era?.songs ?? []))
            },
            prepareBooklet: { await TrackerStore.shared.loadSavedEras() },
            tracker: { [album] in SkinModelFactory.trackerFacts(albumTitle: album.title) },
            elapsed: { [player] in player.elapsed() },
            playingDuration: player.currentTrack == nil ? 0 : player.duration)
    }
}

/// The album page's classic adapter: today's page (`classic`) unless the look for this album's era is built.
struct SkinAlbumRoute<Classic: View>: View {
    let album: Album
    var back: (() -> Void)? = nil
    let classic: () -> Classic

    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    @Environment(\.dismiss) private var dismiss
    @State private var chromeID = UUID()     // this page's claim on the app's chrome

    init(album: Album, back: (() -> Void)? = nil, @ViewBuilder classic: @escaping () -> Classic) {
        self.album = album; self.back = back; self.classic = classic
    }

    var body: some View {
        let art = artOn ? artStore.album(album: album.title, artist: album.artist) : nil
        let skin = LookStore.shared.skin(forEra: SkinModelFactory.eraTitle(album: album.title, art: art))
        if skin == .classic {
            classic()
        } else {
            // the system back button is hidden, so there is always a back action
            WithAlbumModel(album: album, back: back ?? { dismiss() }) { SkinAlbumHost(skin: skin, model: $0) }
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(.hidden, for: .tabBar)
                .navigationBarBackButtonHidden(true)
                // leaving the page (pop, push, tab change, classic look) gives the app's chrome back
                .onAppear { SkinChrome.shared.claim(chromeID) }
                .onDisappear { SkinChrome.shared.release(chromeID) }
        }
    }
}

// MARK: Home

/// Gives `content` the live Home model.
struct WithHomeModel<Content: View>: View {
    var openAlbum: (String) -> Void = { _ in }
    var openSearch: () -> Void = {}
    var openSettings: () -> Void = {}
    var openNowPlaying: () -> Void = {}
    var openLibrary: () -> Void = {}
    var openMadeForYou: () -> Void = {}
    let content: (HomeScreenModel) -> Content

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    @State private var erasCache = HomeErasCache()
    @State private var showShelf = false

    init(openAlbum: @escaping (String) -> Void = { _ in }, openSearch: @escaping () -> Void = {},
         openSettings: @escaping () -> Void = {}, openNowPlaying: @escaping () -> Void = {},
         openLibrary: @escaping () -> Void = {}, openMadeForYou: @escaping () -> Void = {},
         @ViewBuilder content: @escaping (HomeScreenModel) -> Content) {
        self.openAlbum = openAlbum; self.openSearch = openSearch; self.openSettings = openSettings
        self.openNowPlaying = openNowPlaying; self.openLibrary = openLibrary
        self.openMadeForYou = openMadeForYou
        self.content = content
    }

    var body: some View {
        content(homeModel())
            .fullScreenCover(isPresented: $showShelf) { ARShelfView() }
    }

    private func homeModel() -> HomeScreenModel {
        let current = player.currentTrack
        let playing = current.map {
            SkinModelFactory.era(album: $0.album, artist: $0.artist, thumb: $0.thumb,
                                 art: artStore.album(album: $0.album, artist: $0.artist), artOn: artOn)
        }
        let home = erasCache.eras(index: model.index, artRevision: artStore.revision,
                                  playingAlbumID: current.map { SkinModelFactory.albumID(of: $0) },
                                  artOn: artOn) { artStore.album(album: $0.title, artist: $0.artist) }
        return HomeScreenModel(
            eras: home.eras,
            erasID: home.erasID,
            playing: playing,
            playingSong: current.map { SkinModelFactory.song(from: $0) },
            isPlaying: player.isPlaying,
            totalSongs: model.index.tracks.count,
            artistName: home.artistName,
            openAlbum: openAlbum, openSearch: openSearch, openSettings: openSettings,
            playPause: { [player] in player.togglePlayPause() },
            openNowPlaying: openNowPlaying, openLibrary: openLibrary,
            playEra: { [player, albums = model.index.albums] id in
                guard let album = albums.first(where: { $0.id == id }), !album.tracks.isEmpty else { return }
                player.play(tracks: album.tracks, from: 0, shuffle: false)
            },
            shuffleAll: { [player, tracks = model.index.tracks] in player.playSmartShuffled(tracks: tracks) },
            openShelf: { showShelf = true },
            openMadeForYou: openMadeForYou,
            tracker: { [albums = model.index.albums] in
                var facts: [String: EraFacts] = [:]
                for album in albums {
                    if let era = SkinModelFactory.trackerFacts(albumTitle: album.title) { facts[album.id] = era }
                }
                return facts
            },
            prepareTracker: { await TrackerStore.shared.loadSavedEras() },
            elapsed: { [player] in player.elapsed() },
            playingDuration: current == nil ? 0 : player.duration)
    }
}

/// Home's classic adapter: today's scroll content (`classic`) unless the look for the playing era is built.
/// Nothing playing counts as an unknown era.
struct SkinHomeRoute<Classic: View>: View {
    var openAlbum: (String) -> Void
    var openSearch: () -> Void
    var openSettings: () -> Void
    var openNowPlaying: () -> Void = {}
    var openLibrary: () -> Void = {}
    var openMadeForYou: () -> Void = {}
    let classic: () -> Classic

    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault

    init(openAlbum: @escaping (String) -> Void, openSearch: @escaping () -> Void,
         openSettings: @escaping () -> Void, openNowPlaying: @escaping () -> Void = {},
         openLibrary: @escaping () -> Void = {}, openMadeForYou: @escaping () -> Void = {},
         @ViewBuilder classic: @escaping () -> Classic) {
        self.openAlbum = openAlbum; self.openSearch = openSearch; self.openSettings = openSettings
        self.openNowPlaying = openNowPlaying; self.openLibrary = openLibrary
        self.openMadeForYou = openMadeForYou
        self.classic = classic
    }

    var body: some View {
        let skin = SkinModelFactory.homeSkin(track: player.currentTrack, artOn: artOn, artStore: artStore)
        if skin == .classic {
            classic()
        } else {
            WithHomeModel(openAlbum: openAlbum, openSearch: openSearch, openSettings: openSettings,
                          openNowPlaying: openNowPlaying, openLibrary: openLibrary,
                          openMadeForYou: openMadeForYou) {
                SkinHomeHost(skin: skin, model: $0)
            }
        }
    }
}
