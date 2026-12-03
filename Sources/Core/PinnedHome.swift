import Foundation

// One thing pinned to the top of Home: what kind it is and its id (album id, artist name or
// playlist key). Only this is saved; the cover and title are looked up in the library.
struct PinnedItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case album, playlist, artist
    }

    let kind: Kind
    let itemID: String

    var id: String { kind.rawValue + ":" + itemID }
}

// The pinned list: newest pin first, no repeats, at most 12. Pure logic, no UI.
struct PinnedHome: Equatable {
    static let maxCount = 12

    private(set) var items: [PinnedItem] = []

    init(items: [PinnedItem] = []) {
        // Clean up whatever was saved: drop repeats (first one wins) and cut to the limit.
        var seen = Set<String>()
        var clean: [PinnedItem] = []
        for item in items where seen.insert(item.id).inserted {
            clean.append(item)
        }
        self.items = Array(clean.prefix(PinnedHome.maxCount))
    }

    func contains(_ kind: PinnedItem.Kind, _ itemID: String) -> Bool {
        items.contains { $0.kind == kind && $0.itemID == itemID }
    }

    // Puts the item first. Pinning something already pinned moves it to the top.
    mutating func pin(_ kind: PinnedItem.Kind, _ itemID: String) {
        items.removeAll { $0.kind == kind && $0.itemID == itemID }
        items.insert(PinnedItem(kind: kind, itemID: itemID), at: 0)
        if items.count > PinnedHome.maxCount {
            items.removeLast(items.count - PinnedHome.maxCount)
        }
    }

    mutating func unpin(_ kind: PinnedItem.Kind, _ itemID: String) {
        items.removeAll { $0.kind == kind && $0.itemID == itemID }
    }

    // Saved form (JSON). Unreadable or missing data gives an empty list.
    static func decode(_ data: Data?) -> PinnedHome {
        guard let data = data,
              let items = try? JSONDecoder().decode([PinnedItem].self, from: data) else { return PinnedHome() }
        return PinnedHome(items: items)
    }

    func encoded() -> Data {
        (try? JSONEncoder().encode(items)) ?? Data()
    }
}
