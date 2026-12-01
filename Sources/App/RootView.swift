import SwiftUI

// Picks the screen for where the app is: signing in, choosing a server, or the library.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        screen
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
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @State private var showNowPlaying = false
    @Namespace private var zoom

    var body: some View {
        content
            .tint(Velvet.Color.primary)
            // Now Playing grows out of the mini player's cover.
            .fullScreenCover(isPresented: $showNowPlaying) {
                NowPlayingView()
                    .environmentObject(player)
                    .environmentObject(listening)
                    .environmentObject(mixes)
                    .navigationTransition(.zoom(sourceID: "nowPlayingZoom", in: zoom))
            }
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
            bar.tabViewBottomAccessory(isEnabled: player.currentTrack != nil) {
                MiniPlayerAccessory(zoom: zoom, open: { showNowPlaying = true })
            }
        } else {
            bar.tabViewBottomAccessory {
                MiniPlayerAccessory(zoom: zoom, open: { showNowPlaying = true })
            }
        }
    }

    private func tabs(floatingMiniPlayer: Bool) -> some View {
        let open = { showNowPlaying = true }
        return TabView {
            HomeView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer, zoom: zoom, open: open))
                .tabItem { Label("Home", systemImage: "house") }
            AlbumsView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer, zoom: zoom, open: open))
                .tabItem { Label("Albums", systemImage: "square.stack") }
            ArtistsView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer, zoom: zoom, open: open))
                .tabItem { Label("Artists", systemImage: "music.mic") }
            PlaylistsView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer, zoom: zoom, open: open))
                .tabItem { Label("Playlists", systemImage: "music.note.list") }
            SearchView()
                .modifier(MiniPlayerInset(enabled: floatingMiniPlayer, zoom: zoom, open: open))
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
    }
}
