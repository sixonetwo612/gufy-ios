import SwiftUI

// Batch 5b: Search's "Lyrics in your library" section: hits from the Gufy server's library-wide lyrics search (when signed in, 3+
// characters, debounced), minus songs the phone's own Lyrics section already shows (`shownKeys`), mapped to local tracks by key and
// played like the rows above. Shows nothing when signed out, offline, or the server is too old.
// Logs hold a status number only, never the search text or a song.
// The search runs in `ServerLyricsLoader`, started by SearchView's own `.task`, so the section itself is only drawn when there are hits
// (no invisible row, no gap).
struct ServerLyricsSection: View {
    @ObservedObject var loader: ServerLyricsLoader
    let shownKeys: Set<String>

    var body: some View {
        let shown = loader.tracks.filter { !shownKeys.contains($0.key) }
        if !shown.isEmpty {
            Section {
                ForEach(Array(shown.indices), id: \.self) { index in
                    PlayableRow(queue: shown, index: index, detail: loader.lines[shown[index].key])
                }
            } header: {
                Text("Lyrics in your library").accessibilityIdentifier("serverLyricsHeader")
            } footer: {
                Text(footerText)
                    .footerText()
            }
        }
    }

    private var footerText: String {
        var text = "Found by your Gufy server"
        if let status = loader.status, status.songs > 0 {
            text += " \u{00B7} lyrics checked for \(status.checked) of \(status.songs) songs"
        }
        return text
    }
}

// Holds the server hits for Search. `search` is called from SearchView's `.task(id:)`; a new query cancels the old call.
@MainActor
final class ServerLyricsLoader: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var lines: [String: String] = [:]      // song key -> the line that matched
    @Published private(set) var status: ServerLyricStatus?
    private var askedStatus = false                // the status is asked once per Search visit
    private var kickedUpload = false               // so is the library upload

    // Waits for the typing to stop, asks the server, and keeps the hits the phone has. A new query cancels this one.
    func search(query: String, shownKeys: Set<String>, model: AppModel, account: GufyAccountModel) async {
        let usable = model.isFake || account.username != nil
        if usable && !kickedUpload {
            kickedUpload = true
            let all = model.index.tracks
            let client = account.client
            let scope = account.uploadScope
            Task { await LibraryUploader.shared.uploadIfNeeded(tracks: all, client: client, scope: scope) }
        }
        guard usable, LyricIndex.needle(query).count >= 3 else {
            clear()
            return
        }
        do {
            try await Task.sleep(nanoseconds: 400_000_000)
        } catch {
            return
        }
        let hits: [ServerLyricHit]
        if model.isFake {
            hits = Self.fakeHits(query: query, tracks: model.index.tracks)
        } else {
            do {
                hits = try await account.client.lyricsSearch(query)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                if let urlError = error as? URLError, urlError.code == .cancelled { return }
                var code = 0
                if case GufyError.server(let number) = error { code = number }
                Log.shared.write("lyrics server search failed status=\(code)")
                clear()
                return
            }
        }
        if Task.isCancelled { return }

        // Map the hits to the phone's own songs (off the main thread: the library can hold 20,000 songs).
        let index = model.index
        let hidden = shownKeys
        let mapped = await Task.detached(priority: .userInitiated) { () -> ([Track], [String: String]) in
            let wanted = Set(hits.map(\.key)).subtracting(hidden)
            var byKey: [String: Track] = [:]
            for track in index.tracks where wanted.contains(track.key) { byKey[track.key] = track }
            var found: [Track] = []
            var matched: [String: String] = [:]
            for hit in hits {
                guard let track = byKey[hit.key], matched[hit.key] == nil else { continue }
                found.append(track)
                matched[hit.key] = hit.line
            }
            return (found, matched)
        }.value
        if Task.isCancelled { return }
        tracks = mapped.0
        lines = mapped.1

        if !mapped.0.isEmpty && !askedStatus {
            askedStatus = true
            if model.isFake {
                status = ServerLyricStatus(songs: 50, checked: 20, found: 12, online: true)
            } else {
                status = try? await account.client.lyricsStatus()
            }
        }
    }

    private func clear() {
        if !tracks.isEmpty { tracks = [] }
        if !lines.isEmpty { lines = [:] }
    }

    // The demo's made-up answer: the first two songs of the demo library match (only for the word "love").
    private static func fakeHits(query: String, tracks: [Track]) -> [ServerLyricHit] {
        guard LyricIndex.needle(query).contains("love") else { return [] }
        let sample = [("Love is a lantern in the dark", 0), ("Take my love across the bay", 1)]
        return sample.compactMap { line, place in
            guard tracks.indices.contains(place) else { return nil }
            let track = tracks[place]
            return ServerLyricHit(key: track.key, file: track.file ?? "", title: track.title,
                                  artist: track.artist, album: track.album, line: line)
        }
    }
}
