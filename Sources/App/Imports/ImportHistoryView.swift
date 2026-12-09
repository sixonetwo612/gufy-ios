import SwiftUI
import UniformTypeIdentifiers

// Batch 9b (B3): the Import listening history page (Settings > Import, or -OpenPage import:history).
// Plays are only stored in the local history. Nothing is ever scrobbled or sent to Last.fm or ListenBrainz.
struct ImportHistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel

    @State private var showPicker = false
    @State private var working = false
    @State private var parsed: HistoryParsed?
    @State private var summary: HistoryImportSummary?
    @State private var message: String?
    @State private var confirmRemove = false

    private var fileTypes: [UTType] {
        HistoryImport.extensions.compactMap { UTType(filenameExtension: $0) } + [.plainText]
    }

    var body: some View {
        List {
            Section {
                Text("Supported exports: Spotify, Last.fm, ListenBrainz.")
                Button("Choose a file") { showPicker = true }
                    .accessibilityIdentifier("importHistoryFileButton")
            }
            if working {
                Section { ProgressView("Reading…") }
            }
            if let summary = summary, let parsed = parsed {
                Section {
                    Text("\(summary.records.count) plays to add\n\(summary.alreadyHere) already here\n\(summary.notInLibrary) not in library\n\(parsed.short) too short\n\(parsed.skipped) skipped")
                        .accessibilityIdentifier("importHistorySummary")
                    Button("Add \(summary.records.count) plays") { add(summary) }
                        .disabled(summary.records.isEmpty)
                        .accessibilityIdentifier("importHistoryAddButton")
                }
            }
            if let message = message {
                Section { Text(message).accessibilityIdentifier("importHistoryMessage") }
            }
            Section {
                Button("Remove imported plays", role: .destructive) { confirmRemove = true }
                    .accessibilityIdentifier("importHistoryRemoveButton")
            }
        }
        .navigationTitle("Import listening history")
        .accessibilityIdentifier("importHistoryPage")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: fileTypes) { result in
            if case .success(let url) = result { readFile(url) }
        }
        .confirmationDialog("Remove every imported play from your history?",
                            isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove imported plays", role: .destructive) { removeAll() }
                .accessibilityIdentifier("importHistoryRemoveConfirm")
            Button("Cancel", role: .cancel) {}
        }
    }

    private func readFile(_ url: URL) {
        working = true
        message = nil
        summary = nil
        parsed = nil
        let name = url.lastPathComponent
        let tracks = model.index.tracks
        let listening = self.listening
        Task {
            let opened = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if opened { url.stopAccessingSecurityScopedResource() }
            guard let data = data else {
                working = false
                message = "That file could not be read."
                return
            }
            let existing = await listening.historySnapshot().records
            let result = await Task.detached(priority: .userInitiated) { () -> (HistoryParsed, HistoryImportSummary) in
                let read = HistoryImport.parse(data: data, fileName: name)
                return (read, HistoryImport.prepare(plays: read.plays, tracks: tracks, existing: existing))
            }.value
            working = false
            parsed = result.0
            summary = result.1
        }
    }

    private func add(_ summary: HistoryImportSummary) {
        let records = summary.records
        Task {
            await listening.addImported(records)
            message = "Added \(records.count) plays"
            self.summary = nil
            self.parsed = nil
        }
    }

    private func removeAll() {
        Task {
            let count = await listening.removeImported()
            message = "Removed \(count) plays"
        }
    }
}
