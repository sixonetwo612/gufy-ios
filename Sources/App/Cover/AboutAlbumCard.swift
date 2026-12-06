import SwiftUI

// "About this album": year, label, number of songs and your plays.
// Sits at the bottom of the More sheet. The label comes from Plex and is kept in memory per album.
struct AboutAlbumCard: View {
    let track: Track
    let accent: Color
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @State private var label: String?

    // The album's songs from the library (just this song when the library has no match).
    private var songs: [Track] {
        let same = model.index.tracks.filter { other in
            track.albumKey.isEmpty ? (other.artist == track.artist && other.album == track.album)
                                   : other.albumKey == track.albumKey
        }
        return same.isEmpty ? [track] : same
    }

    var body: some View {
        let rows = AlbumFacts.rows(tracks: songs, plays: { listening.playCount($0) }, label: label)
        Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("ABOUT THIS ALBUM")
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(rows, id: \.id) { row in
                        HStack(spacing: 14) {
                            Image(systemName: row.icon)
                                .frame(width: 28)
                                .foregroundColor(accent)
                            Text(row.title)
                                .font(Velvet.Font.medium(15, relativeTo: .body))
                                .foregroundColor(Velvet.Color.muted)
                            Spacer()
                            Text(row.value)
                                .font(Velvet.Font.semibold(15, relativeTo: .body))
                                .foregroundColor(Velvet.Color.text)
                                .multilineTextAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("aboutAlbum_" + row.id)
                    }
                    // When you first played this album (known once the stats are worked out).
                    if !track.albumKey.isEmpty, let first = listening.firstHeard.albums[track.albumKey] {
                        HStack(spacing: 14) {
                            Image(systemName: "clock.arrow.circlepath")
                                .frame(width: 28)
                                .foregroundColor(accent)
                            Text("First heard")
                                .font(Velvet.Font.medium(15, relativeTo: .body))
                                .foregroundColor(Velvet.Color.muted)
                            Spacer()
                            Text(first.dateText)
                                .font(Velvet.Font.semibold(15, relativeTo: .body))
                                .foregroundColor(Velvet.Color.text)
                                .multilineTextAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("aboutAlbum_firstHeard")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .velvetCard()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("aboutAlbumCard")
            }
        }
        .task(id: track.albumKey + "|" + track.album) { await loadLabel() }
        .task { await listening.refreshStats() }
    }

    // Offline or failing: the label row is simply missing.
    private func loadLabel() async {
        if model.isFake { label = "Velvet Records"; return }
        let key = track.albumKey
        guard !key.isEmpty, let server = model.server else { label = nil; return }
        if let known = AlbumLabelCache.labels[key] { label = known; return }
        label = nil
        let found = try? await PlexClient(clientID: model.plexClientID).albumLabel(server: server, albumKey: key)
        if Task.isCancelled { return }
        if let found = found { AlbumLabelCache.labels[key] = found }
        label = found ?? nil
    }
}

// Labels already fetched, by album key (only successes are kept).
@MainActor
enum AlbumLabelCache {
    static var labels: [String: String] = [:]
}
