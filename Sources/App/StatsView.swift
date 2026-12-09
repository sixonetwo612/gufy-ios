import SwiftUI

// "Your listening": this week and all time, streaks, favourites and an hour-by-weekday chart.
struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @Environment(\.dismiss) private var dismiss
    @State private var show3D = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let stats = listening.stats, !stats.isEmpty {
                        content(stats)
                    } else if listening.stats == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else {
                        Text("Play some music and your stats will show up here.")
                            .font(Velvet.Font.body)
                            .foregroundColor(Velvet.Color.muted)
                            .padding(20)
                            .accessibilityIdentifier("statsEmpty")
                    }
                }
                .padding(.bottom, 40)
            }
            .velvetBackground(nil)
            .navigationTitle("Your listening")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(MinimizingToolbar())
        }
        .preferredColorScheme(.dark)
        .task(id: listening.historyVersion) { await listening.refreshStats() }
    }

    private func content(_ stats: ListeningStats) -> some View {
        let albums = Dictionary(model.index.albums.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let tracks = Dictionary(model.index.tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: 24) {
            RecapCard()

            HStack(spacing: 12) {
                bigCard("This week", StatsMath.timeText(seconds: stats.weekSeconds), "\(stats.weekPlays) plays")
                bigCard("All time", StatsMath.timeText(seconds: stats.allSeconds), "\(stats.allPlays) plays")
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("statsTotals")

            HStack(spacing: 12) {
                bigCard("Streak", "\(stats.currentStreak) \(stats.currentStreak == 1 ? "day" : "days")", "current")
                bigCard("Best streak", "\(stats.bestStreak) \(stats.bestStreak == 1 ? "day" : "days")", "so far")
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("statsStreaks")

            milestonesSection(stats)
            yearsSection

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VelvetSectionTitle("When you listen")
                    Spacer()
                    if #available(iOS 26, *) {
                        Button(show3D ? "Grid" : "3D") { show3D.toggle() }
                            .buttonStyle(VelvetPillStyle(filled: false))
                            .padding(.trailing, 16)
                            .accessibilityIdentifier("statsChartToggle")
                    }
                }
                chart(stats.grid)
                    .padding(.horizontal, 16)
            }

            ListeningClockView(grid: stats.grid)
                .padding(.horizontal, 16)

            list("Top artists", stats.topArtists.map { ($0.id, $0.id, $0) })
            list("Top albums", stats.topAlbums.map { item in
                let album = albums[item.id]
                return (item.id, album.map { "\($0.title) · \($0.artist)" } ?? "Unknown album", item)
            })
            list("Top songs", stats.topSongs.map { item in
                let track = tracks[item.id]
                return (item.id, track.map { "\($0.title) · \($0.artist)" } ?? "Unknown song", item)
            })
        }
    }

    // Reached rungs as small chips, then the next rung of each ladder with a progress bar.
    @ViewBuilder
    private func milestonesSection(_ stats: ListeningStats) -> some View {
        if !listening.reachedMilestones.isEmpty || !listening.nextMilestones.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                VelvetSectionTitle("Milestones")
                if !listening.reachedMilestones.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(listening.reachedMilestones) { item in
                                Label(item.title, systemImage: "trophy.fill")
                                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                    .foregroundColor(Velvet.Color.text)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Velvet.Color.cardRaised, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if !listening.nextMilestones.isEmpty {
                VStack(spacing: 14) {
                    ForEach(listening.nextMilestones) { item in
                        let done = ListeningFacts.measure(item.kind, stats: stats, artistCount: listening.artistCount)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Next: \(item.title)")
                                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.text)
                                Spacer()
                                Text("\(Milestone.grouped(done)) / \(Milestone.grouped(item.value))")
                                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            ProgressView(value: Double(min(done, item.value)), total: Double(max(1, item.value)))
                                .tint(Velvet.Color.primary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(14)
                .velvetCard()
                .padding(.horizontal, 16)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("statsMilestones")
        }
    }

    // One "Year in review" row per year with plays, newest first.
    @ViewBuilder
    private var yearsSection: some View {
        if !listening.reviewYears.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                VelvetSectionTitle("Year in review")
                VStack(spacing: 0) {
                    ForEach(Array(listening.reviewYears.enumerated()), id: \.element) { index, year in
                        NavigationLink {
                            YearReviewView(year: year)
                        } label: {
                            HStack {
                                Text("\(String(year)) in review")
                                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.text)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundColor(Velvet.Color.muted)
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("yearReviewRow-\(year)")
                        if index < listening.reviewYears.count - 1 { Divider().overlay(Velvet.Color.rule) }
                    }
                }
                .velvetCard()
                .padding(.horizontal, 16)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("statsYears")
        }
    }

    @ViewBuilder
    private func chart(_ grid: [[Int]]) -> some View {
        if #available(iOS 26, *), show3D {
            StatsChart3D(grid: grid)
        } else {
            StatsHeatmap(grid: grid)
        }
    }

    private func bigCard(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(Velvet.Font.caps).foregroundColor(Velvet.Color.muted)
            Text(value).font(Velvet.Font.serif(28, relativeTo: .title2)).foregroundColor(Velvet.Color.text)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(note).font(Velvet.Font.medium(13, relativeTo: .footnote)).foregroundColor(Velvet.Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard()
        .accessibilityElement(children: .combine)
    }

    private func list(_ title: String, _ rows: [(String, String, RankedItem)]) -> some View {
        Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    VelvetSectionTitle(title)
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(Velvet.Font.bold(14, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.faint)
                                    .frame(width: 22)
                                Text(row.1)
                                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.text)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(row.2.plays) plays")
                                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                    .foregroundColor(Velvet.Color.muted)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 14)
                            if index < rows.count - 1 { Divider().overlay(Velvet.Color.rule) }
                        }
                    }
                    .velvetCard()
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}
