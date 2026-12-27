import Foundation

// A folder of playlists. `items` are Plex playlist keys or smart playlist ids, in the order they were added.
struct PlaylistFolder: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var items: [String]
}

// Everything about playlists that lives only on the phone. Rules that must always hold:
// - An item is in at most one folder.
// - Deleting a folder keeps its playlists.
// - An id that no longer exists is skipped when shown; it is removed from storage only by
//   `prune`, after the playlists were really loaded.
// - Looking at another Plex server never empties a folder: a key is forgotten only when the same
//   server listed it the last time and does not list it now.
struct SmartLibrary: Codable, Equatable {
    private(set) var playlists: [SmartPlaylist] = []
    private(set) var folders: [PlaylistFolder] = []
    private(set) var lastLoad: PlaylistLoad?     // what Plex listed last time (nil before the first load)

    struct PlaylistLoad: Codable, Equatable {
        var server: String
        var keys: [String]      // sorted, so an unchanged list is not saved again
    }

    init() {}

    func playlist(_ id: UUID) -> SmartPlaylist? { playlists.first { $0.id == id } }

    // Adds a new smart playlist, or replaces the one with the same id.
    mutating func save(_ playlist: SmartPlaylist) {
        if let at = playlists.firstIndex(where: { $0.id == playlist.id }) {
            playlists[at] = playlist
        } else {
            playlists.append(playlist)
        }
    }

    mutating func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        move(id.uuidString, to: nil)
    }

    @discardableResult
    mutating func addFolder(name: String) -> UUID {
        let folder = PlaylistFolder(id: UUID(), name: name, items: [])
        folders.append(folder)
        return folder.id
    }

    mutating func renameFolder(_ id: UUID, to name: String) {
        if let at = folders.firstIndex(where: { $0.id == id }) { folders[at].name = name }
    }

    mutating func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
    }

    func folder(of item: String) -> UUID? { folders.first { $0.items.contains(item) }?.id }

    // Puts the item in this folder (nil: in none).
    mutating func move(_ item: String, to folderID: UUID?) {
        if folderID != nil && folder(of: item) == folderID { return }
        for at in folders.indices { folders[at].items.removeAll { $0 == item } }
        if let at = folders.firstIndex(where: { $0.id == folderID }) { folders[at].items.append(item) }
    }

    // Call only after `server` really listed its playlists: forgets the ones deleted there.
    mutating func prune(plexKeys: Set<String>, server: String) {
        // An answer with no playlists at all is not trusted.
        guard !plexKeys.isEmpty else { return }
        if let last = lastLoad, last.server == server {
            let gone = Set(last.keys).subtracting(plexKeys)
            for at in folders.indices { folders[at].items.removeAll { gone.contains($0) } }
        }
        lastLoad = PlaylistLoad(server: server, keys: plexKeys.sorted())
    }
}
