import SwiftUI

// Batch 9a (B3): one era: its story, timeline and counts, then its songs.
struct TrackerEraPage: View {
    let sheetID: String
    let eraName: String
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        if let source = store.source(sheetID) {
            TrackerEraContent(source: source, eraName: eraName)
        } else {
            TrackerMissingPage()
        }
    }
}

private struct TrackerEraContent: View {
    let source: TrackerSource
    let eraName: String
    @ObservedObject private var store = TrackerStore.shared
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @StateObject private var playable = TrackerPlayableModel()

    private var key: String { TrackerHelp.key(source.sheetID, source.eraGid) }

    var body: some View {
        let eras = store.eras(sheet: source.sheetID, gid: source.eraGid)
        let era = eras.first { $0.name == eraName }
        TrackerPage(title: eraName, subtitle: era?.subtitle, identifier: "trackerEra",
                    refresh: { await store.load(sheet: source.sheetID, gid: source.eraGid, withImages: true, force: true) }) {
            if let era = era {
                facts(era)
                LazyVStack(spacing: 8) {
                    ForEach(era.songs) { song in
                        TrackerSongRow(song: song, playable: playable.isPlayable(song)) { play(song, in: era) }
                    }
                }
                .padding(.horizontal, 16)
            } else if store.busy.contains(key) {
                TrackerNote(text: "Reading the sheet...")
            } else {
                TrackerNote(text: "That era is not on the sheet.")
            }
        }
        .task { await store.load(sheet: source.sheetID, gid: source.eraGid, withImages: true) }
        .task(id: "\(eras.count)-\(model.index.albums.count)") {
            await playable.update(artist: source.artist, eras: eras, index: model.index)
        }
    }

    // Story, timeline and counts as short labelled blocks. Empty ones are left out.
    @ViewBuilder
    private func facts(_ era: TrackerEra) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            block("Counts", era.counts)
            block("Timeline", era.timeline)
            block("Story", era.story)
            if !era.names.isEmpty { block("Other names", era.names.joined(separator: ", ")) }
        }
        .padding(.horizontal, 20)
        .accessibilityIdentifier("eraFacts")
    }

    @ViewBuilder
    private func block(_ label: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(label.uppercased())
                    .font(Velvet.Font.caps)
                    .foregroundColor(Velvet.Color.muted)
                Text(text)
                    .font(Velvet.Font.medium(14, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // Plays the song and the library songs after it in this era.
    private func play(_ song: TrackerSong, in era: TrackerEra) {
        let queue = playable.queue(era.songs)
        guard let at = queue.firstIndex(where: { $0.song.row == song.row }) else { return }
        player.play(tracks: queue.map { $0.track }, from: at)
    }
}
