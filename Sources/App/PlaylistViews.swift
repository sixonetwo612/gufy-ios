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

// Shows a plain-English alert when a playlist change fails.
private struct PlaylistErrorAlert: ViewModifier {
    @Binding var text: String?

    func body(content: Content) -> some View {
        content.alert("Playlist not changed", isPresented: Binding(
            get: { text != nil },
            set: { if !$0 { text = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(text ?? "")
        }
    }
}

extension View {
    func playlistErrorAlert(_ text: Binding<String?>) -> some View {
        modifier(PlaylistErrorAlert(text: text))
    }
}

struct PlaylistsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var path: [PageRoute]
    @State private var asking = false
    @State private var newName = ""
    @State private var deleting: Playlist?
    @State private var errorText: String?

    private func create() {
        let name = newName
        newName = ""
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            do { try await model.createPlaylist(title: name, tracks: []) }
            catch { errorText = PlaylistFailure.text(error) }
        }
    }

    private func delete(_ playlist: Playlist) {
        Task {
            do { try await model.deletePlaylist(key: playlist.key) }
            catch { errorText = PlaylistFailure.text(error) }
        }
    }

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
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive, action: { deleting = playlist }) {
                            Label("Delete", systemImage: "trash")
                        }
                        .accessibilityIdentifier("deletePlaylistSwipe")
                    }
                    .accessibilityIdentifier("playlistCell")
                }
            }
            .listStyle(.plain)
            .velvetPlayerWash(isList: true)
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { asking = true }) {
                        Image(systemName: "plus").accessibilityLabel("New playlist")
                    }
                    .accessibilityIdentifier("newPlaylist")
                }
            }
            .navigationDestination(for: PageRoute.self) { PageDestination(route: $0) }
        }
        .alert("New playlist", isPresented: $asking) {
            TextField("Name", text: $newName)
            Button("Create", action: create)
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .confirmationDialog("Delete this playlist?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { playlist in
            Button("Delete \(playlist.title)", role: .destructive) { delete(playlist) }
                .accessibilityIdentifier("confirmDeletePlaylist")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The songs stay in your library.")
        }
        .playlistErrorAlert($errorText)
        .undoBanner()
    }
}

struct PlaylistView: View {
    @EnvironmentObject private var downloads: DownloadsModel
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmingDelete = false
    @State private var errorText: String?

    // The newest copy (after a rename or a reorder); the passed one if it has just been deleted.
    private var live: Playlist {
        model.index.playlists.first(where: { $0.key == playlist.key }) ?? playlist
    }

    private func run(_ work: @MainActor @escaping () async throws -> Void) {
        Task {
            do { try await work() }
            catch { errorText = PlaylistFailure.text(error) }
        }
    }

    var body: some View {
        let list = live
        List {
            PlaylistHeader(title: list.title, tracks: list.tracks)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(SwiftUI.Color.clear)
                .listRowSeparator(.hidden)
            ForEach(Array(list.tracks.indices), id: \.self) { index in
                PlayableRow(queue: list.tracks, index: index)
            }
            .onDelete(perform: list.isEditable ? { offsets in
                run { try await model.removeFromPlaylist(key: list.key, offsets: offsets) }
            } : nil)
            .onMove(perform: list.isEditable ? { source, destination in
                run { try await model.movePlaylistItems(key: list.key, from: source, to: destination) }
            } : nil)
        }
        .listStyle(.plain)
        .velvetPlayerWash(isList: true)
        .navigationTitle(list.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DownloadButton(kind: .playlist, key: list.key, start: { downloads.downloadPlaylist(list) })
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton().accessibilityIdentifier("editPlaylist")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(action: { newName = list.title; renaming = true }) {
                        Label("Rename", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("renamePlaylist")
                    Button(role: .destructive, action: { confirmingDelete = true }) {
                        Label("Delete playlist", systemImage: "trash")
                    }
                    .accessibilityIdentifier("deletePlaylist")
                } label: {
                    Image(systemName: "ellipsis.circle").accessibilityLabel("Playlist options")
                }
                .accessibilityIdentifier("playlistMenu")
            }
        }
        .alert("Rename playlist", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") {
                let name = newName
                guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                run { try await model.renamePlaylist(key: list.key, to: name) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this playlist?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) {
                run {
                    try await model.deletePlaylist(key: list.key)
                    dismiss()
                }
            }
            .accessibilityIdentifier("confirmDeletePlaylist")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The songs stay in your library.")
        }
        .playlistErrorAlert($errorText)
    }
}

// A small picker: choose a playlist to add `tracks` to, or make a new one with them.
struct AddToPlaylistSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let tracks: [Track]
    @State private var asking = false
    @State private var newName = ""
    @State private var errorText: String?

    private func finish(_ work: @MainActor @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                dismiss()
            } catch {
                errorText = PlaylistFailure.text(error)
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button(action: { newName = ""; asking = true }) {
                    Label("New playlist", systemImage: "plus")
                }
                .accessibilityIdentifier("pickerNewPlaylist")
                ForEach(model.index.playlists) { playlist in
                    Button(action: { finish { try await model.addToPlaylist(key: playlist.key, tracks: tracks) } }) {
                        PlaylistRow(playlist: playlist)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pickerPlaylist")
                }
            }
            .listStyle(.plain)
            .navigationTitle("Add to playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
            .alert("New playlist", isPresented: $asking) {
                TextField("Name", text: $newName)
                Button("Create") {
                    let name = newName
                    guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    finish { try await model.createPlaylist(title: name, tracks: tracks) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .playlistErrorAlert($errorText)
        }
        .presentationDetents([.medium, .large])
    }
}
