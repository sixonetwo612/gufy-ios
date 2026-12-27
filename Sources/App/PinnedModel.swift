import SwiftUI

// What is pinned to the top of Home, kept on the phone. Shared so every screen sees the same list.
@MainActor
final class PinnedModel: ObservableObject {
    static let shared = PinnedModel()

    @Published private(set) var list: PinnedHome

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        list = PinnedHome.decode(defaults.data(forKey: QuickWinKeys.pinnedHome))
    }

    // After a settings restore: read storage again.
    func reloadFromDefaults() {
        list = PinnedHome.decode(defaults.data(forKey: QuickWinKeys.pinnedHome))
    }

    func isPinned(_ kind: PinnedItem.Kind, _ itemID: String) -> Bool {
        list.contains(kind, itemID)
    }

    func pin(_ kind: PinnedItem.Kind, _ itemID: String) {
        list.pin(kind, itemID)
        save()
    }

    // Unpinning offers an Undo.
    func unpin(_ kind: PinnedItem.Kind, _ itemID: String) {
        list.unpin(kind, itemID)
        save()
        UndoCenter.shared.offer("Unpinned from Home") { [weak self] in
            self?.pin(kind, itemID)
        }
    }

    private func save() {
        defaults.set(list.encoded(), forKey: QuickWinKeys.pinnedHome)
    }
}

// The long-press item "Pin to Home" / "Unpin".
private struct PinMenu: ViewModifier {
    @ObservedObject private var pins = PinnedModel.shared
    @EnvironmentObject private var model: AppModel
    let kind: PinnedItem.Kind
    let itemID: String
    var extra: AnyView? = nil
    @State private var sharing: Album?

    func body(content: Content) -> some View {
        content.sheet(item: $sharing) { AlbumShareSheet(album: $0) }
        .contextMenu {
            extra
            // Albums can also be shared (a picture plus a link that opens it in Gufy).
            if kind == .album, let album = model.index.album(id: itemID) {
                Button(action: { sharing = album }) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            if pins.isPinned(kind, itemID) {
                Button(action: { pins.unpin(kind, itemID) }) {
                    Label("Unpin", systemImage: "pin.slash")
                }
            } else {
                Button(action: { pins.pin(kind, itemID) }) {
                    Label("Pin to Home", systemImage: "pin")
                }
            }
        }
    }
}

extension View {
    // `extra`: more menu items, shown above the pin ones (a row can have only one hold menu).
    func pinMenu(_ kind: PinnedItem.Kind, id: String, extra: AnyView? = nil) -> some View {
        modifier(PinMenu(kind: kind, itemID: id, extra: extra))
    }
}
