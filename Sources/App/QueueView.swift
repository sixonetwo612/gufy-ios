import SwiftUI

// The play queue: what played, what is playing and what comes next.
// Next-up songs can be dragged around or swiped away; tap any song to jump to it.
struct QueueView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.queue.current {
                    Section {
                        QueueRow(title: current.track.title, artist: current.track.shownArtist, playing: true)
                            .accessibilityIdentifier("queueCurrent")
                    } header: {
                        Text("Playing now")
                    }
                }
                Section {
                    upcomingRows
                } header: {
                    Text("Next up")
                }
                if !player.queue.history.isEmpty {
                    Section {
                        ForEach(player.queue.history) { item in
                            Button(action: { player.jump(toQueueID: item.id) }) {
                                QueueRow(title: item.track.title, artist: item.track.shownArtist, playing: false)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Played")
                    }
                }
            }
            .listStyle(.plain)
            .modifier(QueueReorderContainer(player: player))
            .velvetPlayerWash(isList: true)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { dismiss() }) {
                        Text("Done")
                            .font(Velvet.Font.bold(16, relativeTo: .body))
                            .foregroundStyle(Velvet.Color.text)
                    }
                    .accessibilityIdentifier("queueDone")
                }
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
            }
        }
    }
}

extension QueueView {
    private func upcomingRow(_ item: QueueItem) -> some View {
        Button(action: { player.jump(toQueueID: item.id) }) {
            QueueRow(title: item.track.title, artist: item.track.shownArtist, playing: false)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("queueRow")
    }

    // The next-up songs. iOS 27 has its own drag-to-reorder (`reorderable` + `reorderContainer`
    // on the list); older versions use `onMove`. Swiping a row away works on both.
    @ViewBuilder
    fileprivate var upcomingRows: some View {
        if #available(iOS 27, *) {
            ForEach(player.queue.upcoming) { item in upcomingRow(item) }
                .reorderable()
                .onDelete { offsets in player.removeUpcoming(atOffsets: offsets) }
        } else {
            ForEach(player.queue.upcoming) { item in upcomingRow(item) }
                .onMove { source, destination in
                    player.moveUpcoming(fromOffsets: source, toOffset: destination)
                }
                .onDelete { offsets in player.removeUpcoming(atOffsets: offsets) }
        }
    }
}

// iOS 27: turns the drop of a dragged row into the same "move" the older onMove gives.
private struct QueueReorderContainer: ViewModifier {
    let player: PlayerModel

    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content.reorderContainer(for: QueueItem.self) { difference in
                let upcoming = player.queue.upcoming
                let moved = IndexSet(upcoming.indices.filter { difference.sources.contains(upcoming[$0].id) })
                var target = upcoming.count
                if case .before(let id) = difference.destination.position,
                   let at = upcoming.firstIndex(where: { $0.id == id }) {
                    target = at
                }
                if !moved.isEmpty {
                    player.moveUpcoming(fromOffsets: moved, toOffset: target)
                }
            }
        } else {
            content
        }
    }
}

private struct QueueRow: View {
    let title: String
    let artist: String
    let playing: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(artist)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(1)
            }
            Spacer()
            if playing {
                Image(systemName: "speaker.wave.2.fill").foregroundColor(.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}
