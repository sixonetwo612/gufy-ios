import SwiftUI

// Batch 9a (B3): the era grid of a tracker: a picture, name, subtitle and song counts per era.
struct TrackerErasPage: View {
    let sheetID: String
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        if let source = store.source(sheetID) {
            TrackerErasContent(source: source)
        } else {
            TrackerMissingPage()
        }
    }
}

private struct TrackerErasContent: View {
    let source: TrackerSource
    @ObservedObject private var store = TrackerStore.shared
    @EnvironmentObject private var model: AppModel
    @StateObject private var playable = TrackerPlayableModel()
    @State private var playableOnly = false

    private var key: String { TrackerHelp.key(source.sheetID, source.eraGid) }

    var body: some View {
        let eras = store.eras(sheet: source.sheetID, gid: source.eraGid)
        let feed = store.feed(for: source)
        let unseenEras = feed.unseenEras
        let shown = playableOnly ? eras.filter { playable.playableCount($0) > 0 } : eras
        TrackerPage(title: source.name, subtitle: source.artist, identifier: "trackerEras",
                    refresh: { await store.load(sheet: source.sheetID, gid: source.eraGid, withImages: true, force: true) }) {
            header(unseen: feed.unseen.count)
            if eras.isEmpty {
                if store.busy.contains(key) {
                    TrackerNote(text: "Reading the sheet...")
                } else if store.failed.contains(key) {
                    TrackerNote(text: "Could not read the sheet. Pull down to try again.")
                } else {
                    TrackerNote(text: TrackerText.noEras).accessibilityIdentifier("trackerNoEras")
                }
            } else {
                if store.failed.contains(key) {
                    TrackerNote(text: "Could not reach the sheet. Showing the copy saved on this phone.")
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)],
                          spacing: 18) {
                    ForEach(shown) { era in
                        tile(era, isNew: unseenEras.contains(era.name))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .task {
            await store.loadTabs(for: source)
            await store.load(sheet: source.sheetID, gid: source.eraGid, withImages: true)
        }
        .task(id: "\(eras.count)-\(model.index.albums.count)") {
            await playable.update(artist: source.artist, eras: eras, index: model.index)
        }
    }

    // The Playable switch and the link to the news.
    private func header(unseen: Int) -> some View {
        HStack(spacing: 12) {
            Toggle("Playable", isOn: $playableOnly)
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .tint(Velvet.Color.primary)
                .fixedSize()
                .accessibilityIdentifier("playableFilter")
            Spacer()
            NavigationLink(value: PageRoute.tracker(.news(source.sheetID))) {
                Text(unseen > 0 ? "News (\(unseen))" : "News")
                    .font(Velvet.Font.bold(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trackerNewsLink")
        }
        .padding(.horizontal, 20)
    }

    private func tile(_ era: TrackerEra, isNew: Bool) -> some View {
        let count = TrackerText.countLine(songs: era.songs.count, playable: playable.playableCount(era))
        return ZStack(alignment: .topTrailing) {
            NavigationLink(value: PageRoute.tracker(.era(sheet: source.sheetID, era: era.name))) {
                VStack(alignment: .leading, spacing: 6) {
                    TrackerEraPicture(address: store.images[key]?[era.name], name: era.name)
                    Text(era.name)
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(2)
                    if !era.subtitle.isEmpty {
                        Text(era.subtitle)
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(2)
                    }
                    Text(count)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(era.name), \(count)")
            .accessibilityIdentifier("eraTile.\(era.name)")
            if isNew {
                Text("New")
                    .font(Velvet.Font.bold(11, relativeTo: .caption2))
                    .foregroundColor(Velvet.Color.ink)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(Velvet.Color.primary))
                    .padding(6)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("eraNewBadge")
            }
        }
    }
}
