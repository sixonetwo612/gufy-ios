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
                    ForEach(player.queue.upcoming) { item in
                        Button(action: { player.jump(toQueueID: item.id) }) {
                            QueueRow(title: item.track.title, artist: item.track.shownArtist, playing: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("queueRow")
                        .upNextReorderable()
                    }
                    .onMove { source, destination in
                        player.moveUpcoming(fromOffsets: source, toOffset: destination)
                    }
                    .onDelete { offsets in
                        player.removeUpcoming(atOffsets: offsets)
                    }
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

// iOS 27 drag to reorder for the Next up rows (the .onMove above still works on iOS 18 to 26).
extension View {
    @ViewBuilder
    func upNextReorderable() -> some View {
        if #available(iOS 27, *) {
            self.reorderContainer(for: QueueItem.self, isEnabled: true) { _ in }
        } else {
            self
        }
    }
}
