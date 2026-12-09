import SwiftUI

// The Downloads screen: every album and playlist kept on the phone, with its size and progress.
struct DownloadsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: DownloadsModel
    @State private var askDeleteAll = false

    var body: some View {
        // Reading revision makes the list redraw when downloads change.
        _ = downloads.revision
        let groups = downloads.groups
        let auto = downloads.autoSummary
        return Group {
            if groups.isEmpty && auto.songs == 0 {
                empty
            } else {
                list(groups, auto: auto)
            }
        }
        .velvetPlayerWash(isList: !groups.isEmpty || auto.songs > 0)
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !groups.isEmpty || auto.songs > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Delete all", role: .destructive) { askDeleteAll = true }
                        .accessibilityIdentifier("downloadsDeleteAll")
                }
            }
        }
        .confirmationDialog("Delete all downloads?", isPresented: $askDeleteAll, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) { downloads.removeAll() }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The songs stay in your library. Only the copies on this phone are removed.")
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(Velvet.Color.muted)
            Text("Albums and playlists you download appear here.")
                .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("downloadsEmpty")
    }

    private func list(_ groups: [DownloadGroup], auto: (songs: Int, bytes: Int64)) -> some View {
        List {
            if let pause = downloads.pause {
                Label(DownloadPlan.text(for: pause), systemImage: "pause.circle")
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("downloadsPause")
            }
            ForEach(groups) { group in
                row(group)
            }
            if auto.songs > 0 {
                // Songs kept by themselves (liked songs, recently played songs). Change this in Settings.
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .frame(width: 56)
                        .foregroundColor(Velvet.Color.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kept automatically")
                            .lineLimit(1)
                        Text("\(auto.songs) songs · \(DownloadPlan.sizeText(auto.bytes))")
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .velvetRow()
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Kept automatically, \(auto.songs) songs")
                .accessibilityIdentifier("downloadsAutoRow")
            }
            Text("Total: \(DownloadPlan.sizeText(downloads.totalBytes))")
                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.muted)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("downloadsTotal")
        }
        .listStyle(.plain)
    }

    // The album or playlist this download came from, when it is still in the library.
    private func destination(_ group: DownloadGroup) -> AnyView? {
        switch group.kind {
        case .album:
            if let album = model.index.albums.first(where: { $0.id == group.key }) {
                return AnyView(AlbumView(album: album))
            }
        case .playlist:
            if let playlist = model.index.playlists.first(where: { $0.key == group.key }) {
                return AnyView(PlaylistView(playlist: playlist))
            }
        }
        return nil
    }

    @ViewBuilder
    private func row(_ group: DownloadGroup) -> some View {
        let content = rowContent(group)
        Group {
            if let page = destination(group) {
                NavigationLink { page } label: { content }
            } else {
                content
            }
        }
        .velvetRow()
        .accessibilityIdentifier("downloadRow")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                downloads.remove(kind: group.kind, key: group.key)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func rowContent(_ group: DownloadGroup) -> some View {
        let progress = downloads.state(kind: group.kind, key: group.key)
        var detail = ""
        if let progress = progress {
            let size = DownloadPlan.sizeText(progress.bytes)
            detail = progress.isComplete
                ? size
                : "\(progress.done) of \(progress.total) songs · \(size)"
        }
        return HStack(spacing: 12) {
            CoverView(thumb: group.thumb, title: group.title, pixels: 150, corner: 6)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .lineLimit(1)
                if !group.subtitle.isEmpty {
                    Text(group.subtitle)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                }
                if !detail.isEmpty {
                    Text(detail)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if progress?.isComplete == true {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(Velvet.Color.muted)
            }
        }
        .contentShape(Rectangle())
    }
}
