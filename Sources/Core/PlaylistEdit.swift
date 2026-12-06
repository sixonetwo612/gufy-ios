import Foundation

// Playlist changes done on a list in memory: used for the fake library (no network) and to
// show a remove or a move at once while Plex is still being told.
enum PlaylistEdit {
    // A new playlist at the end of the list. `nextID` hands out entry ids.
    static func create(_ lists: inout [Playlist], key: String, title: String, tracks: [Track], nextID: () -> String) {
        lists.append(Playlist(key: key, title: title, tracks: tracks, itemIDs: tracks.map { _ in nextID() }))
    }

    static func add(_ lists: inout [Playlist], key: String, tracks: [Track], nextID: () -> String) {
        guard let at = lists.firstIndex(where: { $0.key == key }) else { return }
        lists[at].tracks += tracks
        lists[at].itemIDs += tracks.map { _ in nextID() }
    }

    static func remove(_ lists: inout [Playlist], key: String, itemID: String) {
        guard let at = lists.firstIndex(where: { $0.key == key }),
              lists[at].isEditable,
              let spot = lists[at].itemIDs.firstIndex(of: itemID) else { return }
        lists[at].tracks.remove(at: spot)
        lists[at].itemIDs.remove(at: spot)
    }

    // Puts the entry right after `after` (nil = first).
    static func move(_ lists: inout [Playlist], key: String, itemID: String, after: String?) {
        guard let at = lists.firstIndex(where: { $0.key == key }),
              lists[at].isEditable,
              let from = lists[at].itemIDs.firstIndex(of: itemID) else { return }
        let song = lists[at].tracks.remove(at: from)
        lists[at].itemIDs.remove(at: from)
        var to = 0
        if let after = after, let spot = lists[at].itemIDs.firstIndex(of: after) { to = spot + 1 }
        lists[at].tracks.insert(song, at: to)
        lists[at].itemIDs.insert(itemID, at: to)
    }

    static func rename(_ lists: inout [Playlist], key: String, title: String) {
        guard let at = lists.firstIndex(where: { $0.key == key }) else { return }
        lists[at].title = title
    }

    static func delete(_ lists: inout [Playlist], key: String) {
        lists.removeAll { $0.key == key }
    }

    // For a drag in a list: the entries that were dragged, each with the entry it must sit after
    // (nil = top) on Plex. Sent in this order, each one's predecessor is already in place.
    static func moves(ids old: [String], source: IndexSet, destination: Int) -> [(itemID: String, after: String?)] {
        // Same result as SwiftUI's move(fromOffsets:toOffset:).
        let picked = source.filter { old.indices.contains($0) }.map { old[$0] }
        var order = old
        for spot in source.sorted(by: >) where order.indices.contains(spot) { order.remove(at: spot) }
        let before = source.filter { $0 < destination }.count
        order.insert(contentsOf: picked, at: min(max(destination - before, 0), order.count))
        let dragged = Set(source.compactMap { old.indices.contains($0) ? old[$0] : nil })
        var steps: [(itemID: String, after: String?)] = []
        for (spot, id) in order.enumerated() where dragged.contains(id) {
            steps.append((id, spot == 0 ? nil : order[spot - 1]))
        }
        return steps
    }
}
