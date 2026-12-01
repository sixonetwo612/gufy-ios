import SwiftUI

// Picks the screen for where the app is: signing in, choosing a server, or the library.
struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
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
    @Environment(\.openURL) private var openURL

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
                    VStack(spacing: 12) {
                        Text("Your code")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Text(code)
                            .font(.system(.title3, design: .monospaced))
                            .textSelection(.enabled)
                            .accessibilityIdentifier("pinCode")
                        if let url = model.authURL {
                            Button("Open Plex sign-in") { openURL(url) }
                                .buttonStyle(.borderedProminent)
                        }
                        ProgressView("Waiting for Plex…")
                        Button("Cancel") { model.cancelSignIn() }
                    }
                } else {
                    Button(action: { model.beginSignIn() }) {
                        Text("Sign in with Plex")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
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
        // Open Plex's page by itself as soon as there is a code.
        .onChange(of: model.authURL) { _, newValue in
            if let url = newValue { openURL(url) }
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

// The five tabs.
struct MainTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
            AlbumsView()
                .tabItem { Label("Albums", systemImage: "square.stack") }
            ArtistsView()
                .tabItem { Label("Artists", systemImage: "music.mic") }
            PlaylistsView()
                .tabItem { Label("Playlists", systemImage: "music.note.list") }
            SearchView()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
    }
}
