import SwiftUI

// The "Move to folder" submenu of a playlist's hold menu.
struct MoveToFolderMenu: View {
    @ObservedObject private var store = SmartPlaylistStore.shared
    let item: String                  // Plex key or smart playlist id
    let newFolder: () -> Void

    var body: some View {
        let current = store.library.folder(of: item)
        Menu {
            ForEach(store.library.folders) { folder in
                Button(action: { store.change { $0.move(item, to: folder.id) } }) {
                    Label(folder.name, systemImage: folder.id == current ? "checkmark" : "folder")
                }
            }
            Button(action: newFolder) {
                Label("New folder…", systemImage: "folder.badge.plus")
            }
            if current != nil {
                Button(action: { store.change { $0.move(item, to: nil) } }) {
                    Label("Take out of folder", systemImage: "arrow.up.left")
                }
            }
        } label: {
            Label("Move to folder", systemImage: "folder")
        }
    }
}

// A folder's line in the list; tap to open or close it.
struct FolderRow: View {
    let name: String
    let count: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .foregroundColor(Velvet.Color.primary)
                Text(name)
                    .font(Velvet.Font.bold(17, relativeTo: .headline))
                Spacer()
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                Image(systemName: open ? "chevron.down" : "chevron.right")
                    .foregroundColor(Velvet.Color.muted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityIdentifier("folderRow")
        .accessibilityValue(open ? "Open" : "Closed")
    }
}
