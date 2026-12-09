import SwiftUI

// Batch 9a (B3): the page for a tracker route (list of trackers, a sheet's tabs, the era grid, one era, the news).
// RootView's PageDestination and the "-OpenPage tracker:..." launch flag land here.
struct TrackerDestination: View {
    let route: TrackerRoute

    var body: some View {
        switch route {
        case .list: TrackerListPage()
        case .sheet(let id): TrackerSheetPage(sheetID: id)
        case .eras(let id): TrackerErasPage(sheetID: id)
        case .era(let sheet, let era): TrackerEraPage(sheetID: sheet, eraName: era)
        case .news(let id): TrackerNewsPage(sheetID: id)
        }
    }
}

// The route a tracker's tile opens: its era grid, or its table when it has no era tab.
func trackerHomeRoute(_ source: TrackerSource) -> PageRoute {
    source.eraGid.isEmpty ? .tracker(.sheet(source.sheetID)) : .tracker(.eras(source.sheetID))
}

// Shown when a page is asked for a tracker that is not saved.
struct TrackerMissingPage: View {
    var body: some View {
        TrackerPage(title: "Tracker", identifier: "trackerMissing") {
            TrackerNote(text: "That tracker is not in your list any more.")
        }
    }
}

// Every saved tracker.
struct TrackerListPage: View {
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        TrackerPage(title: "Trackers", subtitle: "Fan-made sheets of unreleased songs", identifier: "trackerList") {
            if store.sources.isEmpty {
                TrackerNote(text: "No trackers yet. Add one in Settings, under Artists and trackers.")
            }
            LazyVStack(spacing: 10) {
                ForEach(store.sources) { source in
                    NavigationLink(value: trackerHomeRoute(source)) {
                        HStack(spacing: 14) {
                            SheetGlowTile(sheetID: source.sheetID, artist: source.artist)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .font(Velvet.Font.semibold(17, relativeTo: .headline))
                                    .foregroundColor(Velvet.Color.text)
                                    .lineLimit(2)
                                Text(source.artist)
                                    .font(Velvet.Font.medium(13, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            Spacer()
                            let unseen = store.unseenCount(source)
                            if unseen > 0 {
                                Text("\(unseen) new")
                                    .font(Velvet.Font.bold(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.ink)
                                    .padding(.horizontal, 10)
                                    .frame(height: 24)
                                    .background(Capsule().fill(Velvet.Color.primary))
                                    .accessibilityIdentifier("trackerUnseenBadge")
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                            .fill(Color.white.opacity(0.045)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trackerTile.\(source.sheetID)")
                }
            }
            .padding(.horizontal, 16)
        }
        .task { await store.prepare(store.sources) }
    }
}
