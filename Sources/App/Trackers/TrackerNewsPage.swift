import SwiftUI

// Batch 9a (B3): what changed on a tracker's era tab, newest first, grouped by day.
// Opening the page marks everything seen.
struct TrackerNewsPage: View {
    let sheetID: String
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        if let source = store.source(sheetID) {
            TrackerNewsContent(source: source)
        } else {
            TrackerMissingPage()
        }
    }
}

private struct TrackerNewsContent: View {
    let source: TrackerSource
    @ObservedObject private var store = TrackerStore.shared

    var body: some View {
        let groups = TrackerHelp.newsByDay(store.feed(for: source).items)
        TrackerPage(title: "News", subtitle: source.name, identifier: "trackerNews") {
            if groups.isEmpty {
                TrackerNote(text: "No news yet. News appears when the sheet changes after you have read it once.")
                    .accessibilityIdentifier("trackerNewsEmpty")
            }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(entries(groups)) { entry in
                    if let day = entry.day {
                        Text(day.formatted(date: .abbreviated, time: .omitted))
                            .font(Velvet.Font.caps)
                            .foregroundColor(Velvet.Color.muted)
                            .padding(.top, 8)
                    } else if let item = entry.item {
                        row(item)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .task {
            await store.prepare([source])
            store.markSeen(source)
        }
    }

    // Day headings and items as one flat list, so the lazy stack has a single kind of loop.
    private struct Entry: Identifiable {
        let id: String
        var day: Date?
        var item: TrackerNewsItem?
    }

    private func entries(_ groups: [TrackerNewsDay]) -> [Entry] {
        var out: [Entry] = []
        for (g, group) in groups.enumerated() {
            out.append(Entry(id: "day\(g)", day: group.day, item: nil))
            for (i, item) in group.items.enumerated() {
                out.append(Entry(id: "item\(g)-\(i)", day: nil, item: item))
            }
        }
        return out
    }

    private func row(_ item: TrackerNewsItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VelvetTag(text: item.kind.label, highlighted: item.kind == .newEra || item.kind == .newSong)
                if !item.era.isEmpty {
                    Text(item.era)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                }
            }
            Text(item.title)
                .font(Velvet.Font.semibold(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
            if !item.detail.isEmpty {
                Text(item.detail)
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(shape.fill(Color.white.opacity(0.045)).overlay(shape.stroke(Velvet.Color.rule, lineWidth: 1)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trackerNewsItem")
    }
}
