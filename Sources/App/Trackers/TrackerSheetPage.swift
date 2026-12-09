import SwiftUI

// Batch 9a (B3): a tracker's tabs as tables: a tab picker, then the tab's songs as a lazy list.
struct TrackerSheetPage: View {
    let sheetID: String
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        if let source = store.source(sheetID) {
            TrackerSheetContent(source: source)
        } else {
            TrackerMissingPage()
        }
    }
}

private struct TrackerSheetContent: View {
    let source: TrackerSource
    @ObservedObject private var store = TrackerStore.shared
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @StateObject private var playable = TrackerPlayableModel()
    @State private var gid: String = ""

    private var currentGid: String { gid.isEmpty ? source.eraGid : gid }
    private var key: String { TrackerHelp.key(source.sheetID, currentGid) }
    private var eras: [TrackerEra] { store.eras(sheet: source.sheetID, gid: currentGid) }

    var body: some View {
        let songs = eras.flatMap { $0.songs }
        TrackerPage(title: source.name, subtitle: source.artist, identifier: "trackerSheet",
                    refresh: { await store.load(sheet: source.sheetID, gid: currentGid, force: true) }) {
            tabPicker
            if store.busy.contains(key) && songs.isEmpty {
                TrackerNote(text: "Reading the sheet...")
            } else if songs.isEmpty {
                TrackerNote(text: store.failed.contains(key)
                            ? "Could not read the sheet. Pull down to try again." : "No songs on this tab.")
            }
            LazyVStack(spacing: 8) {
                ForEach(songs) { song in
                    TrackerSongRow(song: song, playable: playable.isPlayable(song)) { play(song, in: songs) }
                }
            }
            .padding(.horizontal, 16)
        }
        .task(id: currentGid) {
            await store.loadTabs(for: source)
            await store.load(sheet: source.sheetID, gid: currentGid)
        }
        .task(id: "\(key)-\(songs.count)-\(model.index.albums.count)") {
            await playable.update(artist: source.artist, eras: eras, index: model.index)
        }
    }

    private var tabPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(store.tabs(for: source)) { tab in
                    let chosen = tab.gid == currentGid
                    Button { gid = tab.gid } label: {
                        Text(tab.name)
                            .font(Velvet.Font.bold(13, relativeTo: .subheadline))
                            .foregroundColor(chosen ? Velvet.Color.ink : Velvet.Color.text)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(chosen ? Velvet.Color.text : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trackerTab.\(tab.name)")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // Plays the song and the library songs after it on this tab.
    private func play(_ song: TrackerSong, in songs: [TrackerSong]) {
        let queue = playable.queue(songs)
        guard let at = queue.firstIndex(where: { $0.song.row == song.row }) else { return }
        player.play(tracks: queue.map { $0.track }, from: at)
    }
}
