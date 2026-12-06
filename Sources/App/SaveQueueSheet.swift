import SwiftUI

// Queue > menu > Save as playlist: asks for a name and makes a Plex playlist of `tracks` (in queue order),
// or adds the songs to a playlist that already exists.
struct SaveQueueSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let tracks: [Track]
    @State private var name = ""
    @State private var busy = false
    @State private var errorText: String?

    // Runs a change, closes the sheet when it worked, shows an alert when it did not.
    private func finish(_ work: @MainActor @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            do {
                try await work()
                dismiss()
            } catch {
                errorText = PlaylistFailure.text(error)
            }
            busy = false
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("New playlist") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("saveQueueName")
                    Button("Save") {
                        let title = name.trimmingCharacters(in: .whitespaces)
                        finish { try await model.createPlaylist(title: title.isEmpty ? "Queue" : title, tracks: tracks) }
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("saveQueueConfirm")
                }
                if !model.index.playlists.isEmpty {
                    Section("Or add to a playlist") {
                        ForEach(model.index.playlists) { playlist in
                            Button(action: { finish { try await model.addToPlaylist(key: playlist.key, tracks: tracks) } }) {
                                PlaylistRow(playlist: playlist)
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            .accessibilityIdentifier("saveQueueExisting")
                        }
                    }
                }
            }
            .navigationTitle("Save as playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
            .playlistErrorAlert($errorText)
        }
        .onAppear { if name.isEmpty { name = QueueHistory.title(for: tracks) } }
    }
}
