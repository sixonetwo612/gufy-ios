import SwiftUI

// Picks the screen for where the app is: signing in, choosing a server, or the library.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        screen
            .font(Velvet.Font.body)
            // Navigation bar titles follow the font and theme (the bars already on screen too).
            .onChange(of: LookStore.shared.font) { _, _ in GufyApp.setUpNavigationBarFonts() }
            .onChange(of: LookStore.shared.theme) { _, _ in GufyApp.setUpNavigationBarFonts() }
            // Back from another app (or the Plex page): ask plex.tv about the PIN at once.
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active { model.appBecameActive() }
            }
    }

    @ViewBuilder
    private var screen: some View {
        switch model.phase {
        case .starting:
            ProgressView()
        case .signedOut:
            SignInView()
        case .choosingServer:
            ServerPickerView()
        case .ready:
            MainTabView()
        }
    }
}

// Sign in with a Plex PIN: show the code, open Plex's page, wait for approval.
struct SignInView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "music.note.house.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.accentColor)
                Text("Gufy")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                Text("Sign in with your Plex account to see your music.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)

                if let code = model.pinCode {
                    if model.pinKind == .code {
                        ShortCodeWaitingView(code: code)
                    } else {
                        ApprovePageWaitingView(code: code)
                    }
                } else {
                    // Plex's approve page is the main way (it works on the phone since
                    // forwardUrl was dropped); the short code on plex.tv/link is the backup.
                    Button(action: { model.beginSignIn(kind: .strong) }) {
                        Text("Sign in with Plex")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("signInWithPage")
                    Button(action: { model.beginSignIn(kind: .code) }) {
                        Text("Sign in with a code")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("signInButton")
                }

                if let message = model.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding(32)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SettingsButton()
                }
            }
        }
    }
}

// Waiting on Plex's approve page (the normal way), with the short code as a visible
// second choice in case Plex shows its home page instead of the approve button.
private struct ApprovePageWaitingView: View {
    @EnvironmentObject private var model: AppModel
    let code: String

    var body: some View {
        VStack(spacing: 12) {
            Text("Approve Gufy on the Plex page. If you closed it, open it again.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)   // wrap, never cut off
            if model.showCodeHint {
                Text("Plex showed its home page instead of an approve button? Use a code instead.")
                    .font(.footnote)
                    .foregroundColor(.orange)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("codeHint")
            }
            Button(action: { model.openSignInPage() }) {
                Text("Open Plex sign-in").frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("openPlexPage")
            Button(action: { model.useCodeInstead() }) {
                Text("Use a code instead").frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("useCodeInstead")
            ProgressView("Waiting for Plex…")
            // The long code is only shown small, for checking against the log.
            Text(code)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier("pinCode")
            Button("Cancel") { model.cancelSignIn() }
        }
    }
}

// The fallback: a short code, shown big and spaced out, typed on plex.tv/link.
private struct ShortCodeWaitingView: View {
    @EnvironmentObject private var model: AppModel
    let code: String

    var body: some View {
        VStack(spacing: 12) {
            Text("Your code")
                .font(.footnote)
                .foregroundColor(.secondary)
            Text(code)
                .font(.system(size: 48, weight: .bold, design: .monospaced))
                .tracking(12)                    // space between letters, easy to read
                .textSelection(.enabled)
                .accessibilityIdentifier("pinCode")
            Text("Type this code on plex.tv/link (signed in to Plex), then tap Submit there.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: { model.openSignInPage() }) {
                Text("Open plex.tv/link").frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("openPlexPage")
            ProgressView("Waiting for Plex…")
            Button("Cancel") { model.cancelSignIn() }
        }
    }
}

// Shown when the account has more than one server (or none answered).
struct ServerPickerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if model.isLookingForServers {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for your Plex server…")
                    }
                }
                ForEach(model.servers) { server in
                    Button(action: { model.choose(server) }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(server.name)
                                .font(.headline)
                            Text(server.remote ? "Over the internet" : "On this network")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                if let message = model.message {
                    Text(message)
                        .foregroundColor(.secondary)
                }
                if !model.isLookingForServers {
                    Button("Look again") {
                        Task { await model.findServers() }
                    }
                    Button("Sign out", role: .destructive) { model.signOut() }
                }
            }
            .navigationTitle("Choose a server")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SettingsButton()
                }
            }
        }
    }
}

// The five tabs. On iOS 26 the mini player is the tab bar's bottom accessory and the bar
// shrinks while scrolling down; before that the mini player floats above the bar.
struct MainTabView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var quick = QuickActions.shared
    @State private var showNowPlaying = false
    @State private var showSwap = false   // Looks as themes: the quick-swap screen
    @State private var selection: MainTab = SpeedProbe.startTab ?? .home   // another one only in a speed run
    // The pages opened from outside (Spotlight), one list per tab that can show them.
    @State private var homePath: [PageRoute] = []
    @State private var albumsPath: [PageRoute] = []
    @State private var artistsPath: [PageRoute] = []
    @State private var playlistsPath: [PageRoute] = []
    @Namespace private var zoom
    // What the Home skin needs to be worked out (the same inputs SkinHomeRoute uses).
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    // Set while a skin draws an album page (it brings its own mini player).
    @ObservedObject private var chrome = SkinChrome.shared

    // True while a skin (not classic) draws the Home root screen: it brings its own mini player and
    // Home / Library / Search row, so the app's tab bar, mini player and liquid edge step aside.
    // Pushing a page from Home (the path is not empty) or switching tab brings the app's chrome back.
    private var skinOwnsChrome: Bool {
        guard selection == .home, homePath.isEmpty else { return false }
        return SkinModelFactory.homeSkin(track: player.currentTrack, artOn: artOn, artStore: artStore) != .classic
    }

    // Changes when the playing cover changes or the tint setting is switched.
    private var tintKey: String {
        "\(player.currentTrack?.thumb ?? "-")|\(player.currentTrack?.album ?? "-")|\(LookStore.shared.coverTint)"
    }

    var body: some View {
        content
            .overlay { EdgeLiquidLayer(hidden: showNowPlaying || skinOwnsChrome || chrome.albumOwnsChrome) }     // the liquid edge above the mini player
            .modifier(LookShuffleWatcher())                          // "Shuffle looks": a new look for each album
            .traitsSheets()                                          // Build a set and More like this
            .tint(Velvet.Color.primary)
            // "Tint the app to the playing cover": work out the playing cover's colour and give it to the look store.
            .task(id: tintKey) {
                let store = LookStore.shared
                if let track = player.currentTrack, store.coverTint {
                    let tint = await CoverTint.tint(thumb: track.thumb, title: track.album, model: model)
                    // A newer song may have started meanwhile; its own task sets the tint.
                    if !Task.isCancelled { store.setPlayingTint(tint) }
                } else {
                    store.setPlayingTint(nil)
                }
            }
            // A page was asked for (a tapped Spotlight result): go there.
            .onAppear {
                LaunchPage.applyOnce(to: router, isFake: model.isFake)
                openPending()
                openSearchIfAsked()
                openLinkIfAsked()
                quick.runPending()
            }
            .onChange(of: router.pending) { _, _ in openPending() }
            // The library or mixes may still be loading when the app is opened by a tap.
            .onChange(of: model.index.albums.count) { _, _ in openPending(); openLinkIfAsked(); quick.runPending() }
            .onChange(of: mixes.mixes.count) { _, _ in openPending(); quick.runPending() }
            .onChange(of: quick.pending) { _, _ in quick.runPending() }
            // Search was asked for (a quick action): show that tab.
            .onChange(of: router.link) { _, _ in openLinkIfAsked() }
            .onChange(of: router.openSearch) { _, _ in openSearchIfAsked() }
            // A skin's Home asked for the Library or for Now Playing.
            .onChange(of: router.openLibrary) { _, _ in openLibraryIfAsked() }
            .onChange(of: router.openNowPlaying) { _, _ in openNowPlayingIfAsked() }
            // A party link was opened: the join sheet shows with its code filled in.
            .sheet(isPresented: Binding(get: { router.partyCode != nil },
                                        set: { if !$0 { router.partyCode = nil } })) {
                PartyJoinSheet(initialCode: router.partyCode ?? "")
            }
            // A listen-along link was opened (Batch 9c).
            .sheet(isPresented: Binding(get: { router.listenCode != nil },
                                        set: { if !$0 { router.listenCode = nil } })) {
                ListenAlongSheet(initialCode: router.listenCode ?? "")
            }
            // Now Playing: a full-screen page over everything. It flies up out of the mini player
            // (the small cover grows into the big one as the page fades in) and closes by pulling
            // it down, which reverses the flight. Not a system cover, so the finger can drag it.
            .overlay {
                ZStack {
                    if showNowPlaying {
                        NowPlayingRoute(close: { showNowPlaying = false }, openSwap: { showSwap = true })
                            .transition(.modifier(active: NowPlayingFlight(progress: 0),
                                                  identity: NowPlayingFlight(progress: 1)))
                            .zIndex(1)
                    }
                }
                // Out here, so the flight's rounded clip covers the whole screen, not just the safe area.
                .ignoresSafeArea()
                .animation(.spring(response: 0.45, dampingFraction: 0.88), value: showNowPlaying)
            }
            // Hold the Now Playing background: the quick-swap screen for looks.
            .fullScreenCover(isPresented: $showSwap) {
                LookSwapView(close: { showSwap = false })
                    .environmentObject(model)
                    .environmentObject(player)
                    .environmentObject(listening)
                    .environmentObject(mixes)
            }
    }

    // A shared link: show the album it names; if the library has no such album, open Search.
    private func openLinkIfAsked() {
        guard let link = router.link, model.phase == .ready, !model.index.albums.isEmpty else { return }
        router.link = nil
        if let album = link.findAlbum(in: model.index.albums) {
            router.pending = .album(album.id)
        } else {
            router.openSearch = true
        }
    }

    private func openLibraryIfAsked() {
        guard router.openLibrary else { return }
        router.openLibrary = false
        selection = .albums
    }

    private func openNowPlayingIfAsked() {
        guard router.openNowPlaying else { return }
        router.openNowPlaying = false
        showNowPlaying = true
    }

    private func openSearchIfAsked() {
        guard router.openSearch else { return }
        router.openSearch = false
        selection = .search
        showNowPlaying = false
    }

    // Shows the page in `router.pending` on the right tab, then clears it.
    // Waits while the library (or the mixes) has not loaded yet; an unknown id is dropped.
    private func openPending() {
        guard let pending = router.pending, model.phase == .ready else { return }
        let index = model.index
        let route: PageRoute
        let tab: MainTab
        switch pending {
        case .album(let id):
            if index.albums.isEmpty { return }
            guard index.albums.contains(where: { $0.id == id }) else { router.pending = nil; return }
            route = .album(id); tab = .albums
        case .artist(let name):
            if index.artists.isEmpty { return }
            guard index.artists.contains(where: { $0.name == name }) else { router.pending = nil; return }
            route = .artist(name); tab = .artists
        case .playlist(let key):
            if index.playlists.isEmpty { return }
            guard index.playlists.contains(where: { $0.key == key }) else { router.pending = nil; return }
            route = .playlist(key); tab = .playlists
        case .mix(let id):
            if mixes.mixes.isEmpty { return }
            guard mixes.mixes.contains(where: { $0.id == id }) else { router.pending = nil; return }
            route = .mix(id); tab = .home
        case .tracker(let trackerRoute):
            route = .tracker(trackerRoute); tab = .home
        case .importPage(let importRoute):
            route = .importPage(importRoute); tab = .home
        case .moments:
            route = .moments; tab = .home
        }
        switch tab {
        case .home: homePath = [route]
        case .albums: albumsPath = [route]
        case .artists: artistsPath = [route]
        case .playlists: playlistsPath = [route]
        case .search: break
        }
        selection = tab
        showNowPlaying = false
        router.pending = nil
    }

    @ViewBuilder
    private var content: some View {
        if #available(iOS 26, *) {
            modernTabs
        } else {
            tabs(floatingMiniPlayer: true)
        }
    }

    @available(iOS 26, *)
    @ViewBuilder
    private var modernTabs: some View {
        let bar = tabs(floatingMiniPlayer: false).tabBarMinimizeBehavior(.onScrollDown)
        if #available(iOS 26.1, *) {
            // The accessory is switched off while nothing is loaded.
            bar.tabViewBottomAccessory(isEnabled: player.currentTrack != nil && !skinOwnsChrome && !chrome.albumOwnsChrome) {
                MiniPlayerAccessory(zoom: zoom, open: { showNowPlaying = true })
            }
        } else {
            bar.tabViewBottomAccessory {
                // iOS 26.0 cannot switch the accessory off, so it shows nothing while a skin owns the chrome.
                if !skinOwnsChrome && !chrome.albumOwnsChrome {
                    MiniPlayerAccessory(zoom: zoom, open: { showNowPlaying = true })
                }
            }
        }
    }

    private func tabs(floatingMiniPlayer: Bool) -> some View {
        let open = { showNowPlaying = true }
        return TabView(selection: $selection) {
            HomeView(path: $homePath)
                // also for an album opened from Home: .automatic here would win over the album page's own .hidden
                .toolbar(skinOwnsChrome || chrome.albumOwnsChrome ? .hidden : .automatic, for: .tabBar)
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer && !skinOwnsChrome && !chrome.albumOwnsChrome, zoom: zoom, open: open))
                .tabItem { Label("Home", systemImage: "house") }
                .tag(MainTab.home)
            AlbumsView(path: $albumsPath)
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer && !chrome.albumOwnsChrome, zoom: zoom, open: open))
                .tabItem { Label("Albums", systemImage: "square.stack") }
                .tag(MainTab.albums)
            ArtistsView(path: $artistsPath)
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer && !chrome.albumOwnsChrome, zoom: zoom, open: open))
                .tabItem { Label("Artists", systemImage: "music.mic") }
                .tag(MainTab.artists)
            PlaylistsView(path: $playlistsPath)
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer && !chrome.albumOwnsChrome, zoom: zoom, open: open))
                .tabItem { Label("Playlists", systemImage: "music.note.list") }
                .tag(MainTab.playlists)
            SearchView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer && !chrome.albumOwnsChrome, zoom: zoom, open: open))
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(MainTab.search)
        }
    }
}

// The tabs, so the tab view can be switched from code.
enum MainTab: Hashable {
    case home, albums, artists, playlists, search
}

// A page pushed from code (not by tapping a link). Each tab's stack knows how to show these.
enum PageRoute: Hashable {
    case album(String)      // Album.id
    case artist(String)     // Artist.name
    case playlist(String)   // Playlist.key
    case mix(String)        // Mix.id
    case tracker(TrackerRoute)   // Batch 9a
    case importPage(ImportRoute) // Batch 9b
    case moments                 // Batch 9d
    case madeForYou              // the looks' door to the mixes and Release radar
    case photoMix                // "Soundtrack this": a photo becomes a mix
}

// Shows the page for a PageRoute, looking the real thing up in the library.
struct PageDestination: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var mixes: MixesModel
    let route: PageRoute

    var body: some View {
        switch route {
        case .album(let id):
            if let album = model.index.album(id: id) { AlbumView(album: album) }
        case .artist(let name):
            if let artist = model.index.artists.first(where: { $0.name == name }) { ArtistView(artist: artist) }
        case .playlist(let key):
            if let playlist = model.index.playlists.first(where: { $0.key == key }) { PlaylistView(playlist: playlist) }
        case .mix(let id):
            if let mix = mixes.mixes.first(where: { $0.id == id }) { MixView(mix: mix) }
        case .tracker(let trackerRoute):
            TrackerDestination(route: trackerRoute)
        case .importPage(let importRoute):
            if importRoute == .playlist { ImportPlaylistView() } else { ImportHistoryView() }
        case .moments:
            MomentsView()
        case .madeForYou:
            MadeForYouPage()
        case .photoMix:
            PhotoMixPage()
        }
    }
}

// UI tests only: `-FakePlex -OpenPage album:<id>` (also artist:, playlist:, mix:) asks for a
// page once at launch, as if a Spotlight result had been tapped.
// Trackers (Batch 9a): tracker:list, tracker:sheet:<sheet id>, tracker:eras:<sheet id>,
// tracker:era:<sheet id>:<era name>, tracker:news:<sheet id>.
@MainActor
enum LaunchPage {
    private static var done = false

    static func applyOnce(to router: AppRouter, isFake: Bool) {
        guard isFake, !done else { return }
        done = true
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-OpenPage"), at + 1 < arguments.count else { return }
        let value = arguments[at + 1]
        guard let colon = value.firstIndex(of: ":") else { return }
        let kind = String(value[..<colon])
        let rest = String(value[value.index(after: colon)...])
        switch kind {
        case "album": router.pending = .album(rest)
        case "artist": router.pending = .artist(rest)
        case "playlist": router.pending = .playlist(rest)
        case "mix": router.pending = .mix(rest)
        case "tracker": if let route = trackerRoute(rest) { router.pending = .tracker(route) }
        case "import":   // Batch 9b: import:playlist, import:history
            if rest == "playlist" { router.pending = .importPage(.playlist) }
            if rest == "history" { router.pending = .importPage(.history) }
        case "moments": router.pending = .moments   // Batch 9d: moments:list
        default: break
        }
    }

    // "list", "sheet:<id>", "eras:<id>", "era:<id>:<era name>" (the era name may hold ':'), "news:<id>".
    static func trackerRoute(_ text: String) -> TrackerRoute? {
        let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        switch (parts.first ?? "", parts.count) {
        case ("list", 1): return .list
        case ("sheet", 2): return .sheet(parts[1])
        case ("eras", 2): return .eras(parts[1])
        case ("news", 2): return .news(parts[1])
        case ("era", 3): return .era(sheet: parts[1], era: parts[2])
        default: return nil
        }
    }
}


// Now Playing's classic adapter: today's NowPlayingView when the look for the playing era is classic,
// else the built look's screen. The era is the art's era title when known, else the album title.
struct NowPlayingRoute: View {
    let close: () -> Void
    let openSwap: () -> Void

    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var artStore = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    // The queue and More sheets a look can ask for (the same ones the classic page opens).
    @State private var showQueue = false
    @State private var showMore = false
    @State private var afterMore: NowPlayingView.MoreChoice?
    @State private var showSongInfo = false
    @State private var showKaraoke = false
    @State private var showStemMixer = false
    @State private var showBeatPads = false
    @State private var showSingRecord = false
    @State private var showMilk = false
    @State private var showLyrics = false

    private var drawnSkin: LookSkin {
        let track = player.currentTrack
        let art = artOn ? track.flatMap { artStore.album(album: $0.album, artist: $0.artist) } : nil
        return LookStore.shared.skin(forEra: track.map { SkinModelFactory.eraTitle(album: $0.album, art: art) })
    }

    // The window's safe-area insets (the overlay is laid out edge to edge, so they are measured here).
    private var windowInsets: EdgeInsets {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let i = scene?.keyWindow?.safeAreaInsets ?? .zero
        return EdgeInsets(top: i.top, leading: i.left, bottom: i.bottom, trailing: i.right)
    }

    var body: some View {
        let skin = drawnSkin
        if skin == .classic {
            NowPlayingView(close: close, openSwap: openSwap)
        } else {
            WithNowPlayingModel(close: close, openSwap: openSwap,
                                openQueue: { showQueue = true }, openMore: { showMore = true },
                                openAlbum: { close(); router.pending = .album($0) }) {
                SkinNowPlayingHost(skin: skin, model: $0)
            }
            .safeAreaPadding(windowInsets)   // this overlay ignores the safe area; a look wants it respected
            .background(Color.black)
            .pullDownToClose(close: close)
            .nowPlayingUndoBanner()
            .accessibilityAddTraits(.isModal)
            .modifier(NowPlayingSheets(
                showQueue: $showQueue, showSongInfo: $showSongInfo, showKaraoke: $showKaraoke,
                showStemMixer: $showStemMixer, showMilk: $showMilk, showLyrics: $showLyrics,
                showMore: $showMore, afterMore: $afterMore,
                showBeatPads: $showBeatPads, showSingRecord: $showSingRecord))
        }
    }
}

// The flight of Now Playing: at progress 0 the page is tiny, down at the mini player's cover
// (bottom left), and transparent; at 1 it fills the screen.
struct NowPlayingFlight: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 44 * (1 - min(progress, 1)), style: .continuous))
            .scaleEffect(0.1 + 0.9 * progress, anchor: UnitPoint(x: 0.12, y: 0.94))
            .opacity(min(progress * 1.6, 1))
    }
}
