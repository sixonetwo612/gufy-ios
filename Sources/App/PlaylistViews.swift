import SwiftUI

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
    @Binding var path: [PageRoute]

    var body: some View {
        NavigationStack(path: $path) {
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
                    .pinMenu(.playlist, id: playlist.key)
                    .accessibilityIdentifier("playlistCell")
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Playlists")
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
        }
        .undoBanner()
    }
}

struct PlaylistView: View {
    @EnvironmentObject private var downloads: DownloadsModel
    let playlist: Playlist

    var body: some View {
        List(Array(playlist.tracks.indices), id: \.self) { index in
            PlayableRow(queue: playlist.tracks, index: index)
        }
        .listStyle(.plain)
        .velvetPlayerWash(isList: true)
        .navigationTitle(playlist.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DownloadButton(kind: .playlist, key: playlist.key, start: { downloads.downloadPlaylist(playlist) })
            }
        }
    }
}

