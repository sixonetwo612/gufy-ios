import SwiftUI

// The play queue: what played, what is playing and what comes next.
// Next-up songs can be dragged around or swiped away; tap any song to jump to it.
struct QueueView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.stillLook) private var still
    @Environment(\.dismiss) private var dismiss
    @State private var savingPlaylist = false
    @State private var showingEarlier = false
    @ObservedObject private var traits = TraitsStore.shared
    // How many next-up songs have traits (worked out when the queue or the traits change, not in `body`).
    @State private var knownUpcoming = 0
    @State private var smoothing = false
    @State private var note: String?
    @AppStorage(AutoplaySetting.key) private var autoplay = true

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
                    autoplayRow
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
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(action: { savingPlaylist = true }) {
                            Label("Save as playlist", systemImage: "text.badge.plus")
                        }
                        .disabled(player.queue.items.isEmpty)
                        .accessibilityIdentifier("queueSavePlaylist")
                        Button(action: smoothOrder) {
                            Label(knownUpcoming >= 2 ? "Smooth order" : "Smooth order (needs 2 analysed songs next up)",
                                  systemImage: "wand.and.stars")
                        }
                        .disabled(knownUpcoming < 2 || smoothing)
                        .accessibilityIdentifier("queueSmooth")
                        Button(action: { showingEarlier = true }) {
                            Label("Earlier queues", systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityIdentifier("queueEarlier")
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("Queue options")
                    }
                    .accessibilityIdentifier("queueMenu")
                }
            }
            .task(id: UpcomingKey(count: player.queue.items.count, index: player.queue.index, known: traits.known)) {
                countKnown()
            }
            .overlay(alignment: .bottom) {
                if let note = note {
                    Text(note)
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(still ? AnyShapeStyle(Velvet.Color.bar) : AnyShapeStyle(.regularMaterial)))
                        .padding(.bottom, 12)
                        .accessibilityIdentifier("queueNote")
                }
            }
            .undoBanner()
            .onAppear { UndoCenter.shared.queueOpen = true }
            .onDisappear { UndoCenter.shared.queueOpen = false }
            .sheet(isPresented: $savingPlaylist) {
                SaveQueueSheet(tracks: player.queue.items.map { $0.track })
            }
            .sheet(isPresented: $showingEarlier) {
                EarlierQueuesView()
            }
        }
    }
}

// What decides whether Smooth order has enough songs to work with.
private struct UpcomingKey: Hashable {
    let count: Int
    let index: Int
    let known: Int
}

extension QueueView {
    private func countKnown() {
        knownUpcoming = player.queue.upcoming.filter { traits.traits(for: $0.track) != nil }.count
    }

    // Queue > menu > Smooth order: reorders the next-up songs (the player does it off the main thread; Undo is offered).
    private func smoothOrder() {
        smoothing = true
        Task {
            let outcome = await player.smoothUpcoming(store: traits)
            smoothing = false
            switch outcome {
            case .alreadySmooth: showNote("Already smooth")
            case .queueChanged: showNote("The queue changed, try again")
            default: break
            }
        }
    }

    // A short message at the bottom that goes away by itself.
    private func showNote(_ text: String) {
        note = text
        Task {
            try? await Task.sleep(for: .seconds(2))
            if note == text { note = nil }
        }
    }

    private func upcomingRow(_ item: QueueItem) -> some View {
        let byAutoplay = player.autoplayItemIDs.contains(item.id)
        return Button(action: { player.jump(toQueueID: item.id) }) {
            QueueRow(title: item.track.title, artist: item.track.shownArtist, playing: false,
                     caption: byAutoplay ? "Autoplay" : nil)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(byAutoplay ? "queueAutoplayRow" : "queueRow")
    }

    // The Autoplay switch under the Next up list. Turning it off removes nothing that was already added.
    private var autoplayRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Autoplay", isOn: $autoplay)
                .accessibilityIdentifier("queueAutoplayToggle")
            Text("Keeps going with songs that fit when the queue ends")
                .font(Velvet.Font.medium(12, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
        }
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
    var caption: String? = nil    // a small line under the artist (for example "Autoplay")

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(artist)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(1)
                if let caption = caption {
                    Text(caption)
                        .font(Velvet.Font.medium(11, relativeTo: .caption2))
                        .foregroundColor(.accentColor)
                        .lineLimit(1)
                }
            }
            Spacer()
            if playing {
                Image(systemName: "speaker.wave.2.fill").foregroundColor(.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}
