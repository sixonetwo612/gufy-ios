import SwiftUI

// Batch 9a (B3): Settings > Artists and trackers > Trackers. Lists the trackers, adds one by a pasted sheet link
// (TrackerParse.sheetID / gid), removes one with a swipe. Saved as JSON under Batch9Keys.trackers.
struct TrackerSettingsView: View {
    @ObservedObject private var store = TrackerStore.shared
    @State private var adding = false

    var body: some View {
        List {
            Section {
                ForEach(store.sources) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name)
                        Text(source.artist).font(.footnote).foregroundColor(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("trackerSettingsRow")
                }
                .onDelete { store.remove(atOffsets: $0) }
                Button("Add tracker") { adding = true }
                    .accessibilityIdentifier("trackerAdd")
            } footer: {
                Text("A tracker is a fan-made Google Sheet that lists an artist's songs era by era, unreleased ones too. Swipe a tracker to remove it.")
                    .footerText()
            }
        }
        .navigationTitle("Trackers")
        .accessibilityIdentifier("trackerSettings")
        .sheet(isPresented: $adding) { TrackerAddSheet() }
    }
}

// The "Add tracker" form: a sheet link and the artist's name.
struct TrackerAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = TrackerStore.shared
    @State private var link = ""
    @State private var artist = ""
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Link to the Google Sheet", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("trackerAddLink")
                    TextField("Artist's name", text: $artist)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("trackerAddArtist")
                } footer: {
                    Text("Use the artist's name as your library spells it, so their songs can be found.")
                        .footerText()
                }
                if let problem = problem {
                    Text(problem)
                        .foregroundColor(.red)
                        .accessibilityIdentifier("trackerAddError")
                }
            }
            .navigationTitle("Add tracker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(working)
                        .accessibilityIdentifier("trackerAddConfirm")
                }
            }
        }
    }

    private func add() {
        working = true
        problem = nil
        Task {
            let result = await store.add(link: link, artist: artist)
            working = false
            if let result = result { problem = result } else { dismiss() }
        }
    }
}
