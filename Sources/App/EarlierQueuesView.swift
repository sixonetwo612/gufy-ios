import SwiftUI

// Queue > menu > Earlier queues: the queues kept by QueueHistory, newest first; tap one to play it again
// (PlayerModel.playEarlier), swipe to forget it.
struct EarlierQueuesView: View {
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var history = QueueHistory.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingClear = false

    var body: some View {
        NavigationStack {
            Group {
                if history.entries.isEmpty {
                    Text("No earlier queues yet")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("earlierEmpty")
                } else {
                    List {
                        ForEach(history.entries) { entry in
                            Button(action: {
                                player.playEarlier(entry)
                                dismiss()
                            }) {
                                row(entry)
                            }
                            .accessibilityIdentifier("earlierQueueRow")
                            .swipeActions {
                                Button(role: .destructive) {
                                    history.remove(id: entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Earlier queues")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { confirmingClear = true }
                        .disabled(history.entries.isEmpty)
                        .accessibilityIdentifier("earlierClear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("earlierDone")
                }
            }
            .confirmationDialog("Forget all earlier queues?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { history.clear() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func row(_ entry: EarlierQueue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text("\(entry.tracks.count) songs · \(entry.savedAt.formatted(.relative(presentation: .named)))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
