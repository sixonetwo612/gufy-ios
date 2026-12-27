import SwiftUI

// A smart playlist in the Playlists list: a filter mark instead of a cover, and its rules in words.
struct SmartPlaylistRow: View {
    let playlist: SmartPlaylist

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Velvet.Color.cardRaised)
                .frame(width: 56, height: 56)
                .overlay(
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(Velvet.Color.primary)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                Text(playlist.summary)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(2)
            }
            Spacer()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .contentShape(Rectangle())
    }
}

// The page of one smart playlist: its songs as they fit right now.
struct SmartPlaylistView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var downloads: DownloadsModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SmartPlaylistStore.shared
    let id: UUID
    @State private var songs: [Track]?      // nil while the first look is running
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        let playlist = store.library.playlist(id)
        List {
            if let playlist = playlist {
                if playlist.needsNewerGufy {
                    note("Needs a newer Gufy. This playlist has a rule this version does not know. It is kept as it is.")
                } else if let songs = songs {
                    PlaylistHeader(title: playlist.name, tracks: songs,
                                   emptyText: playlist.rules.isEmpty ? "No rules yet. Tap Edit to add one."
                                       : "No songs fit these rules. Tap Edit to change them.")
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(SwiftUI.Color.clear)
                        .listRowSeparator(.hidden)
                    note(playlist.summary + " · " + playlist.order.title)
                    ForEach(songs.indices, id: \.self) { index in
                        PlayableRow(queue: songs, index: index)
                    }
                } else {
                    note("Looking through your library…")
                }
            }
        }
        .listStyle(.plain)
        .velvetPlayerWash(isList: true)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .navigationTitle(playlist?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editing = true }
                    .disabled(playlist?.needsNewerGufy != false)
                    .accessibilityIdentifier("smartEdit")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(action: saveAsNormal) {
                        Label("Save as normal playlist", systemImage: "square.and.arrow.down")
                    }
                    .disabled(songs?.isEmpty != false || saving)
                    .accessibilityIdentifier("smartSaveNormal")
                    Button(role: .destructive, action: { confirmingDelete = true }) {
                        Label("Delete smart playlist", systemImage: "trash")
                    }
                    .accessibilityIdentifier("smartDelete")
                } label: {
                    Image(systemName: "ellipsis.circle").accessibilityLabel("Playlist options")
                }
                .accessibilityIdentifier("smartMenu")
            }
        }
        // A newer run cancels this one, and its late answer is dropped.
        .task(id: SmartStamp(playlist, index: model.index, listening: listening, downloads: downloads)) {
            guard let playlist = playlist else { return }
            let found = await SmartSongs.find(playlist, tracks: model.index.tracks,
                                              listening: listening, downloads: downloads)
            if !Task.isCancelled { songs = found }
        }
        .sheet(isPresented: $editing) {
            if let playlist = playlist { SmartEditorView(playlist: playlist) }
        }
        .confirmationDialog("Delete this smart playlist?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete smart playlist", role: .destructive) {
                dismiss()
                store.change { $0.delete(id) }
            }
            .accessibilityIdentifier("confirmDeleteSmart")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The songs stay in your library.")
        }
        .alert("Save as normal playlist", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(13, relativeTo: .footnote))
            .foregroundColor(Velvet.Color.muted)
            .listRowBackground(SwiftUI.Color.clear)
            .listRowSeparator(.hidden)
    }

    private func saveAsNormal() {
        guard let name = store.library.playlist(id)?.name, let songs = songs, !songs.isEmpty else { return }
        saving = true
        Task {
            do {
                try await model.createPlaylist(title: name, tracks: songs)
                message = "Saved. It will not change when the rules find other songs."
            } catch {
                message = PlaylistFailure.text(error)
            }
            saving = false
        }
    }
}
