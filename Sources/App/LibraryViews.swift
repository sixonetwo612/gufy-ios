import SwiftUI

// MARK: building blocks

// An album cover with its title and artist underneath.
struct AlbumTile: View {
    let album: Album
    var width: CGFloat? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(thumb: album.thumb, title: album.title)
            Text(album.title)
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .lineLimit(1)
            Text(album.artist)
                .font(Velvet.Font.medium(12, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
                .lineLimit(1)
        }
        .frame(width: width)
    }
}

// One song in a list: number (on album pages) or a small cover, title, artist, length.
struct TrackRow: View {
    let track: Track
    var showNumber = false

    var body: some View {
        HStack(spacing: 12) {
            if showNumber {
                Text(track.number.map { "\($0)" } ?? "")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                    .frame(width: 28, alignment: .trailing)
            } else {
                CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 4)
                    .frame(width: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .lineLimit(1)
                let second = showNumber ? track.trackArtist : "\(track.shownArtist) · \(track.album)"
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
        }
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

struct HomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    StatusLine()
                        .padding(.horizontal)

                    Text("\(model.index.albums.count) albums · \(model.index.artists.count) artists · \(model.index.tracks.count) songs")
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.horizontal)

                    if !model.index.recentlyAdded.isEmpty {
                        Text("Recently added")
                            .font(Velvet.Font.shelfTitle)
                            .padding(.horizontal)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(model.index.recentlyAdded) { album in
                                    NavigationLink {
                                        AlbumView(album: album)
                                    } label: {
                                        AlbumTile(album: album, width: 150)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if !model.index.playlists.isEmpty {
                        Text("Playlists")
                            .font(Velvet.Font.shelfTitle)
                            .padding(.horizontal)
                        VStack(spacing: 0) {
                            ForEach(model.index.playlists) { playlist in
                                NavigationLink {
                                    PlaylistView(playlist: playlist)
                                } label: {
                                    PlaylistRow(playlist: playlist)
                                        .padding(.horizontal)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !model.index.artists.isEmpty {
                        Text("Artists")
                            .font(Velvet.Font.shelfTitle)
                            .padding(.horizontal)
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
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical)
            }
            .velvetPlayerWash()
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SettingsButton()
                }
            }
            .refreshable {
                await model.refreshNow()
            }
        }
    }
}

// MARK: Albums

struct AlbumsView: View {
    @EnvironmentObject private var model: AppModel
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                StatusLine()
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(model.index.albums) { album in
                        NavigationLink {
                            AlbumView(album: album)
                        } label: {
                            AlbumTile(album: album)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("albumCell")
                    }
                }
                .padding()
            }
            .velvetPlayerWash()
            .navigationTitle("Albums")
        }
    }
}

// One album: glowing cover, details and its songs, on a ground washed in the cover's colour.
struct AlbumView: View {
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
            list(tint: tint)
        }
    }

    private func list(tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return List {
            VStack(spacing: 8) {
                CoverView(thumb: album.thumb, title: album.title, pixels: 600, corner: Velvet.Shape.cover)
                    .frame(width: 240)
                    .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                    .padding(.bottom, 8)
                Text(album.title)
                    .font(Velvet.Font.albumTitle)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("albumTitle")
                Text(album.artist)
                    .font(Velvet.Font.semibold(17, relativeTo: .headline))
                    .foregroundColor(accent)
                Text(details.uppercased())
                    .font(Velvet.Font.caps)
                    .foregroundColor(Velvet.Color.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            ForEach(Array(album.tracks.indices), id: \.self) { index in
                PlayableRow(queue: album.tracks, index: index, showNumber: true)
            }
        }
        .listStyle(.plain)
        .velvetList(tint)
        .tint(accent)
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Artists

struct ArtistsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                StatusLine()
                ForEach(model.index.artists) { artist in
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
                    .accessibilityIdentifier("artistCell")
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Artists")
        }
    }
}

// One artist: their albums, then all their songs.
struct ArtistView: View {
    let artist: Artist

    var body: some View {
        List {
            Text("\(artist.albums.count) albums · \(artist.tracks.count) songs")
                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.muted)
                .accessibilityIdentifier("artistSummary")
            Section {
                ForEach(artist.albums) { album in
                    NavigationLink {
                        AlbumView(album: album)
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(thumb: album.thumb, title: album.title, pixels: 150, corner: 6)
                                .frame(width: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.title)
                                Text(verbatim: album.year.map { String($0) } ?? "")
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                        }
                    }
                    .velvetRow()
                }
            } header: {
                Text("Albums")
            }
            Section {
                ForEach(Array(artist.tracks.indices), id: \.self) { index in
                    PlayableRow(queue: artist.tracks, index: index)
                }
            } header: {
                Text("Songs")
            }
        }
        .listStyle(.plain)
        .velvetPlayerWash(isList: true)
        .navigationTitle(artist.name)
    }
}

// MARK: Playlists

struct PlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        HStack(spacing: 12) {
            CoverView(thumb: playlist.tracks.first?.thumb, title: playlist.title, pixels: 150, corner: 6)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.title)
                Text(playlist.tracks.count == 1 ? "1 song" : "\(playlist.tracks.count) songs")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

struct PlaylistsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                StatusLine()
                if model.index.playlists.isEmpty && !model.isRefreshing {
                    Text("No playlists yet.")
                        .foregroundColor(Velvet.Color.muted)
                }
                ForEach(model.index.playlists) { playlist in
                    NavigationLink {
                        PlaylistView(playlist: playlist)
                    } label: {
                        PlaylistRow(playlist: playlist)
                    }
                    .velvetRow()
                    .accessibilityIdentifier("playlistCell")
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Playlists")
        }
    }
}

struct PlaylistView: View {
    let playlist: Playlist

    var body: some View {
        List(Array(playlist.tracks.indices), id: \.self) { index in
            PlayableRow(queue: playlist.tracks, index: index)
        }
        .listStyle(.plain)
        .velvetPlayerWash(isList: true)
        .navigationTitle(playlist.title)
    }
}

// MARK: Search

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    var body: some View {
        let results = model.index.search(query)
        return NavigationStack {
            List {
                TextField("Artists, albums, songs", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("searchField")

                if !query.isEmpty && results.isEmpty {
                    Text("Nothing found.")
                        .foregroundColor(Velvet.Color.muted)
                }
                if !results.artists.isEmpty {
                    Section {
                        ForEach(results.artists) { artist in
                            NavigationLink(artist.name) { ArtistView(artist: artist) }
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
                                    CoverView(thumb: album.thumb, title: album.title, pixels: 150, corner: 6)
                                        .frame(width: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.title)
                                        Text(album.artist)
                                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                                            .foregroundColor(Velvet.Color.muted)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Albums")
                    }
                }
                if !results.tracks.isEmpty {
                    Section {
                        ForEach(Array(results.tracks.indices), id: \.self) { index in
                            PlayableRow(queue: results.tracks, index: index)
                        }
                    } header: {
                        Text("Songs")
                    }
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Search")
        }
    }
}
