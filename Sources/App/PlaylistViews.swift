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
    @ObservedObject private var smart = SmartPlaylistStore.shared
    @State private var makingSmart = false
    @State private var deletingSmart: SmartPlaylist?
    @State private var closedFolders: Set<UUID> = []
    // Folder naming: a new folder (holding `folderItem`, if any) or a new name for `renamingFolder`.
    @State private var namingFolder = false
    @State private var folderName = ""
    @State private var folderItem: String?
    @State private var renamingFolder: UUID?
    @State private var deletingFolder: PlaylistFolder?

    // One line of the list: a smart playlist or a Plex playlist. `id` is what folders store.
    private enum Item: Identifiable {
        case smart(SmartPlaylist)
        case plex(Playlist)

        var id: String {
            switch self {
            case .smart(let playlist): return playlist.id.uuidString
            case .plex(let playlist): return playlist.key
            }
        }
    }

    private var items: [Item] {
        smart.library.playlists.map(Item.smart) + model.index.playlists.map(Item.plex)
    }

    private func nameFolder(for item: String?, renaming: PlaylistFolder? = nil) {
        folderItem = item
        renamingFolder = renaming?.id
        folderName = renaming?.name ?? ""
        namingFolder = true
    }

    private func saveFolderName() {
        let name = folderName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let renaming = renamingFolder
        let item = folderItem
        smart.change { library in
            if let renaming = renaming {
                library.renameFolder(renaming, to: name)
            } else {
                let id = library.addFolder(name: name)
                if let item = item { library.move(item, to: id) }
            }
        }
    }

    // Folders first, then the playlists that are in none.
    @ViewBuilder private var rows: some View {
        let all = items
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let folders = smart.library.folders
        let filed = Set(folders.flatMap { $0.items })
        ForEach(folders) { folder in
            // Ids of playlists that are not there (now) are skipped.
            let inside = folder.items.compactMap { byID[$0] }
            let open = !closedFolders.contains(folder.id)
            FolderRow(name: folder.name, count: inside.count, open: open) {
                if open { closedFolders.insert(folder.id) } else { closedFolders.remove(folder.id) }
            }
            .velvetRow()
            .contextMenu {
                Button(action: { nameFolder(for: nil, renaming: folder) }) {
                    Label("Rename folder", systemImage: "pencil")
                }
                Button(role: .destructive, action: { deletingFolder = folder }) {
                    Label("Delete folder", systemImage: "trash")
                }
            }
            if open {
                ForEach(inside) { item in
                    row(item, indent: 20)
                }
            }
        }
        ForEach(all.filter { !filed.contains($0.id) }) { item in
            row(item, indent: 0)
        }
    }

    @ViewBuilder private func row(_ item: Item, indent: CGFloat) -> some View {
        let move = MoveToFolderMenu(item: item.id) { nameFolder(for: item.id) }
        switch item {
        case .smart(let playlist):
            NavigationLink {
                SmartPlaylistView(id: playlist.id)
            } label: {
                SmartPlaylistRow(playlist: playlist).padding(.leading, indent)
            }
            .velvetRow()
            .contextMenu {
                move
                Button(role: .destructive, action: { deletingSmart = playlist }) {
                    Label("Delete", systemImage: "trash")
                }
            }
            .accessibilityIdentifier("smartPlaylistCell")
        case .plex(let playlist):
            NavigationLink {
                PlaylistView(playlist: playlist)
            } label: {
                PlaylistRow(playlist: playlist).padding(.leading, indent)
            }
            .velvetRow()
            .pinMenu(.playlist, id: playlist.key, extra: AnyView(move))
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive, action: { deleting = playlist }) {
                    Label("Delete", systemImage: "trash")
                }
                .accessibilityIdentifier("deletePlaylistSwipe")
            }
            .accessibilityIdentifier("playlistCell")
        }
    }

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
                if items.isEmpty && smart.library.folders.isEmpty && !model.isRefreshing {
                    Text("No playlists yet.")
                        .foregroundColor(Velvet.Color.muted)
                }
                rows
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { makingSmart = true }) {
                        Image(systemName: "line.3.horizontal.decrease.circle").accessibilityLabel("New smart playlist")
                    }
                    .accessibilityIdentifier("newSmartPlaylist")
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
        .sheet(isPresented: $makingSmart) { SmartEditorView() }
        .alert(renamingFolder == nil ? "New folder" : "Rename folder", isPresented: $namingFolder) {
            TextField("Name", text: $folderName)
            Button("Save", action: saveFolderName)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this folder?", isPresented: Binding(
            get: { deletingFolder != nil },
            set: { if !$0 { deletingFolder = nil } }
        ), titleVisibility: .visible, presenting: deletingFolder) { folder in
            Button("Delete folder", role: .destructive) { smart.change { $0.deleteFolder(folder.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its playlists are kept.")
        }
        .confirmationDialog("Delete this smart playlist?", isPresented: Binding(
            get: { deletingSmart != nil },
            set: { if !$0 { deletingSmart = nil } }
        ), titleVisibility: .visible, presenting: deletingSmart) { playlist in
            Button("Delete \(playlist.name)", role: .destructive) { smart.change { $0.delete(playlist.id) } }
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
