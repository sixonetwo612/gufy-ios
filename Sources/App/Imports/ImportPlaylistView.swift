import SwiftUI
import UniformTypeIdentifiers

// Batch 9b (B3): the Import playlist page (Settings > Import, or -OpenPage import:playlist).
// Pick a file or paste text, see which songs are in the library, then make the Plex playlists.
struct ImportPlaylistView: View {
    @EnvironmentObject private var model: AppModel

    // One playlist read from the file, with the library song found for each wanted song (nil = not found).
    private struct Preview: Identifiable {
        let id = UUID()
        var title: String
        var songs: [WantedSong]
        var found: [Track?]
        var foundCount: Int { found.compactMap { $0 }.count }
    }

    @State private var showPicker = false
    @State private var pasted = ""
    @State private var working = false
    @State private var previews: [Preview] = []
    @State private var message: String?
    @State private var created: String?

    private var fileTypes: [UTType] {
        PlaylistImport.extensions.compactMap { UTType(filenameExtension: $0) } + [.plainText]
    }

    var body: some View {
        List {
            Section {
                Button("Choose a file") { showPicker = true }
                    .accessibilityIdentifier("importFileButton")
            } footer: {
                Text("CSV, TSV, TXT, M3U, JSON (Spotify) or XML (Apple Music).")
                    .footerText()
            }
            Section("Or paste a list of songs") {
                TextEditor(text: $pasted)
                    .frame(minHeight: 100)
                    .accessibilityIdentifier("importPasteField")
                Button("Read pasted text") { readPasted() }
                    .accessibilityIdentifier("importPasteButton")
            }
            if working {
                Section { ProgressView("Reading…").accessibilityIdentifier("importProgress") }
            }
            if let message = message {
                Section { Text(message).accessibilityIdentifier("importMessage") }
            }
            if let created = created {
                Section { Text(created).accessibilityIdentifier("importCreated") }
            }
            ForEach($previews) { $preview in
                previewSection($preview)
            }
        }
        .navigationTitle("Import playlist")
        .accessibilityIdentifier("importPlaylistPage")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: fileTypes) { result in
            if case .success(let url) = result { readFile(url) }
        }
    }

    // One playlist: name field, the count, the songs (missing ones first) and the Create button.
    private func previewSection(_ preview: Binding<Preview>) -> some View {
        let value = preview.wrappedValue
        let order = Array(value.songs.indices).sorted { a, b in
            (value.found[a] == nil ? 0 : 1) < (value.found[b] == nil ? 0 : 1)
        }
        return Section {
            TextField("Playlist name", text: preview.title)
                .accessibilityIdentifier("importPlaylistTitle")
            Text("\(value.foundCount) of \(value.songs.count) songs found")
                .accessibilityIdentifier("importFoundCount")
            ForEach(order, id: \.self) { index in
                let song = value.songs[index]
                let hit = value.found[index] != nil
                HStack {
                    Image(systemName: hit ? "checkmark.circle.fill" : "questionmark.circle")
                        .foregroundColor(hit ? .green : .orange)
                    VStack(alignment: .leading) {
                        Text(song.title)
                        if !song.artist.isEmpty {
                            Text(song.artist).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Text(hit ? "Found" : "Not found").font(.caption).foregroundColor(.secondary)
                }
            }
            Button("Create playlist") { create(preview.wrappedValue) }
                .disabled(value.foundCount == 0)
                .accessibilityIdentifier("importCreateButton")
        }
    }

    // MARK: reading

    private func readFile(_ url: URL) {
        start()
        let name = url.lastPathComponent
        let tracks = model.index.tracks
        Task {
            // Security-scoped access: the file belongs to another app until we ask.
            let opened = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if opened { url.stopAccessingSecurityScopedResource() }
            guard let data = data else {
                finish(message: "That file could not be read.", previews: [])
                return
            }
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<[Preview], PlaylistImportError> in
                do {
                    return .success(Self.makePreviews(try PlaylistImport.parse(data: data, fileName: name), tracks: tracks))
                } catch let error as PlaylistImportError {
                    return .failure(error)
                } catch {
                    return .failure(.empty)
                }
            }.value
            finish(outcome)
        }
    }

    private func readPasted() {
        start()
        let text = pasted
        let tracks = model.index.tracks
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<[Preview], PlaylistImportError> in
                let lists = PlaylistImport.parse(text: text, name: "Imported playlist")
                return lists.isEmpty ? .failure(.empty) : .success(Self.makePreviews(lists, tracks: tracks))
            }.value
            finish(outcome)
        }
    }

    private nonisolated static func makePreviews(_ lists: [ImportedList], tracks: [Track]) -> [Preview] {
        let index = ImportMatch.Index(tracks: tracks)
        return lists.map { Preview(title: $0.name, songs: $0.songs, found: index.match($0.songs)) }
    }

    private func start() {
        working = true
        message = nil
        created = nil
        previews = []
    }

    private func finish(_ outcome: Result<[Preview], PlaylistImportError>) {
        switch outcome {
        case .success(let list):
            finish(message: nil, previews: list)
        case .failure(.youTubeIdsOnly):
            finish(message: "That YouTube export has only video ids, with no song names to match. Export the playlist as text or CSV instead.", previews: [])
        case .failure(.empty):
            finish(message: "No songs found in that file", previews: [])
        }
    }

    private func finish(message: String?, previews: [Preview]) {
        working = false
        self.message = message
        self.previews = previews
    }

    // MARK: creating

    private func create(_ preview: Preview) {
        let tracks = preview.found.compactMap { $0 }
        Task {
            do {
                try await model.createPlaylist(title: preview.title, tracks: tracks)
                created = "Created \"\(preview.title)\" with \(tracks.count) songs"
            } catch {
                created = PlaylistFailure.text(error)
            }
        }
    }
}
