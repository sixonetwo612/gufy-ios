import SwiftUI

// Batch 9a (B3): the tracker entry points. On an artist page (artist = the artist's name) a row per tracker of
// that artist ("Eras" and "News" with the unseen count); on Home (artist = nil) a shelf of all trackers.
// Shows nothing when there is no matching tracker.
struct TrackerLinks: View {
    let artist: String?
    @ObservedObject private var store = TrackerStore.shared

    // The trackers to show: all of them on Home, those of this artist (ignoring case) on an artist page.
    private var matching: [TrackerSource] {
        guard let artist = artist else { return store.sources }
        return store.sources.filter { $0.artist.caseInsensitiveCompare(artist) == .orderedSame }
    }

    var body: some View {
        Group {
            if !matching.isEmpty {
                if artist == nil { shelf } else { rows }
            }
        }
        .task { await store.prepare(matching) }
    }

    // Artist page: the tracker's name, then Eras and News buttons.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(matching) { source in
                let unseen = store.unseenCount(source)
                VStack(alignment: .leading, spacing: 8) {
                    Text(source.name)
                        .font(Velvet.Font.semibold(16, relativeTo: .headline))
                        .foregroundColor(Velvet.Color.text)
                        .accessibilityIdentifier("trackerRow")
                    HStack(spacing: 10) {
                        NavigationLink(value: trackerHomeRoute(source)) {
                            Text("Eras").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: true))
                        .accessibilityIdentifier("trackerErasLink")
                        NavigationLink(value: PageRoute.tracker(.news(source.sheetID))) {
                            Text(unseen > 0 ? "News (\(unseen))" : "News").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityIdentifier("trackerNewsLink")
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                    .fill(Color.white.opacity(0.045)))
            }
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }

    // Home: a shelf of tiles.
    private var shelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle("Trackers").accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(matching) { source in
                        NavigationLink(value: trackerHomeRoute(source)) {
                            VStack(alignment: .leading, spacing: 4) {
                                SheetGlowTile(sheetID: source.sheetID, artist: source.artist)
                                    .frame(width: 150, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous))
                                Text(source.name)
                                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.text)
                                    .lineLimit(1)
                                Text(source.artist)
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 150)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(source.name) by \(source.artist)")
                        .accessibilityIdentifier("trackerShelfTile.\(source.sheetID)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityIdentifier("shelfTrackers")
    }
}
