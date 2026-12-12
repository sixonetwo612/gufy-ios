import SwiftUI
import Charts

// "<year> in review": swipeable cards made from one calendar year of listening.
// The numbers come from ListeningModel.yearReview (worked out off the main thread).
struct YearReviewView: View {
    let year: Int
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @State private var review: YearReview?
    @State private var loaded = false
    @State private var format: ShareFormat = .story
    // The page being looked at (1...8); the share picture is only drawn on page 8.
    @State private var page = 1

    private let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private let fullMonths = ["January", "February", "March", "April", "May", "June", "July", "August",
                              "September", "October", "November", "December"]

    var body: some View {
        Group {
            if let review {
                pages(review)
            } else if loaded {
                Text("No listening in \(String(year))")
                    .font(Velvet.Font.serif(24, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.muted)
                    .padding(30)
                    .accessibilityIdentifier("yearReviewEmpty")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .velvetBackground(nil)
        .navigationTitle("\(String(year)) in review")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
        .task(id: year) {
            Log.shared.write("year review \(year): opened")
            let start = Date()
            review = await listening.yearReview(year)
            loaded = true
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            Log.shared.write("year review \(year): loaded in \(ms) ms (has data: \(review != nil))")
        }
    }

    // MARK: lookups

    private func songName(_ key: String) -> String {
        model.index.tracks.first { $0.key == key }.map { "\($0.title) · \($0.artist)" } ?? "Unknown song"
    }

    private func albumName(_ key: String) -> String {
        model.index.albums.first { $0.id == key }.map { "\($0.title) · \($0.artist)" } ?? "Unknown album"
    }

    // MARK: pages

    private func pages(_ r: YearReview) -> some View {
        TabView(selection: $page) {
            page(1, "YOUR \(String(year))") {
                bigNumber(Milestone.grouped(r.minutes), "minutes listened")
                HStack(spacing: 12) {
                    smallStat(Milestone.grouped(r.plays), "plays")
                    smallStat(Milestone.grouped(r.daysListened), "days with music")
                }
            }
            page(2, "TOP ARTISTS") { rankList(r.topArtists) { $0 } }
            page(3, "TOP SONGS") { rankList(r.topSongs) { songName($0) } }
            page(4, "TOP ALBUMS") { rankList(r.topAlbums) { albumName($0) } }
            page(5, "MONTH BY MONTH") {
                if let month = r.topMonth, month >= 1, month <= 12 {
                    Text("\(fullMonths[month - 1]) was your biggest month")
                        .font(Velvet.Font.serif(24, relativeTo: .title2))
                        .foregroundColor(Velvet.Color.text)
                }
                MonthBars(values: r.months.map { $0 / 60 }, labels: monthNames,
                          highlight: r.topMonth.map { $0 - 1 }, unit: "min")
                    .frame(height: 220)
            }
            page(6, "NEW TO YOU") {
                bigNumber("\(r.newArtists)", r.newArtists == 1 ? "new artist" : "new artists")
                if let first = r.firstSong {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FIRST SONG OF THE YEAR").font(Velvet.Font.caps).foregroundColor(Velvet.Color.muted)
                        Text(songName(first.track))
                            .font(Velvet.Font.semibold(18, relativeTo: .headline))
                            .foregroundColor(Velvet.Color.text)
                        Text(Date(timeIntervalSince1970: Double(first.time)).formatted(date: .abbreviated, time: .omitted))
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .velvetCard()
                }
            }
            page(7, "HABITS") {
                HStack(spacing: 12) {
                    smallStat(r.busiestHour.map { RecapPrompt.hourText($0) } ?? "-", "busiest hour")
                    smallStat("\(r.bestStreak) \(r.bestStreak == 1 ? "day" : "days")", "best streak")
                }
            }
            page(8, "SUMMARY") {
                Text("\(Milestone.grouped(r.minutes)) minutes, \(Milestone.grouped(r.plays)) plays")
                    .font(Velvet.Font.serif(26, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                if let top = r.topArtists.first {
                    Text("Top artist: \(top.id)").font(Velvet.Font.body).foregroundColor(Velvet.Color.muted)
                }
                ShareControls(format: $format, fileName: "gufy-\(String(year))-in-review",
                              shareTitle: "My \(String(year)) in review", renderKey: "year-\(year)-\(r.plays)",
                              shareId: "yearReviewShare", active: page == 8) { shape in
                    YearShareCard(review: r, format: shape,
                                  topSong: r.topSongs.first.map { songName($0.id) })
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .accessibilityIdentifier("yearReviewPager")
    }

    private func page<Content: View>(_ number: Int, _ title: String,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(Velvet.Font.caps).foregroundColor(Velvet.Color.primary)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("yearReviewPage\(number)")
        .tag(number)
    }

    private func bigNumber(_ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Velvet.Font.serif(64, relativeTo: .largeTitle))
                .foregroundColor(Velvet.Color.text).minimumScaleFactor(0.5).lineLimit(1)
            Text(note).font(Velvet.Font.medium(17, relativeTo: .body)).foregroundColor(Velvet.Color.muted)
        }
    }

    private func smallStat(_ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(Velvet.Font.serif(28, relativeTo: .title2))
                .foregroundColor(Velvet.Color.text).minimumScaleFactor(0.6).lineLimit(1)
            Text(note.uppercased()).font(Velvet.Font.caps).foregroundColor(Velvet.Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard()
        .accessibilityElement(children: .combine)
    }

    private func rankList(_ items: [RankedItem], name: @escaping (String) -> String) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 12) {
                    Text("\(index + 1)").font(Velvet.Font.bold(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.faint).frame(width: 22)
                    Text(name(item.id)).font(Velvet.Font.medium(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text).lineLimit(2)
                    Spacer()
                    Text("\(item.plays) plays").font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                if index < items.count - 1 { Divider().overlay(Velvet.Color.rule) }
            }
        }
        .velvetCard()
    }
}

// Twelve bars (a Swift Charts bar chart); the highlighted one is drawn in the tint colour.
struct MonthBars: View {
    let values: [Int]
    let labels: [String]
    var highlight: Int?
    var unit: String = "plays"

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { index, value in
            BarMark(x: .value("Month", index), y: .value(unit, value))
                .foregroundStyle(index == highlight ? Velvet.Color.primary : Velvet.Color.primary.opacity(0.45))
                .cornerRadius(3)
        }
        .chartXAxis {
            AxisMarks(values: Array(0..<min(12, values.count))) { mark in
                AxisValueLabel {
                    if let i = mark.as(Int.self), i < labels.count {
                        Text(String(labels[i].prefix(1)))
                            .font(Velvet.Font.medium(10, relativeTo: .caption2))
                            .foregroundStyle(Velvet.Color.muted)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Listening per month")
        .accessibilityIdentifier("monthBars")
    }
}

// The picture that gets shared: a plain summary of the year.
struct YearShareCard: View {
    let review: YearReview
    let format: ShareFormat
    let topSong: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            Text("MY \(String(review.year)) IN MUSIC").font(.system(size: 44, weight: .bold))
                .foregroundColor(Velvet.Color.primary)
            Text("\(Milestone.grouped(review.minutes))")
                .font(.system(size: 190, weight: .bold, design: .serif)).minimumScaleFactor(0.4).lineLimit(1)
            Text("minutes listened, \(Milestone.grouped(review.plays)) plays on \(review.daysListened) days")
                .font(.system(size: 44, weight: .medium)).foregroundColor(Velvet.Color.muted)
            if let top = review.topArtists.first {
                line("Top artist", top.id)
            }
            if let topSong { line("Top song", topSong) }
            if let month = review.topMonth, month >= 1, month <= 12 {
                line("Biggest month", Calendar.current.monthSymbols[month - 1])
            }
            Spacer(minLength: 0)
            Text("Gufy").font(.system(size: 40, weight: .semibold)).foregroundColor(Velvet.Color.muted)
        }
        .foregroundColor(Velvet.Color.text)
        .padding(90)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Velvet.Color.groundTop)
    }

    private func line(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 30, weight: .bold)).foregroundColor(Velvet.Color.muted)
            Text(value).font(.system(size: 52, weight: .semibold)).lineLimit(2)
        }
    }
}

// The Home card that opens the review in December and January.
struct YearReviewCard: View {
    let year: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Label("YOUR \(String(year)) IN REVIEW", systemImage: "calendar")
                        .font(Velvet.Font.caps).foregroundColor(Velvet.Color.primary)
                    Text("See your year in music")
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Velvet.Color.muted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .velvetCard(radius: Velvet.Shape.hero / 1.4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("yearReviewCard")
    }
}

// A banner for a milestone just reached; dismissing or tapping it marks it as seen.
struct MilestoneBanner: View {
    let milestone: Milestone
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "trophy.fill").font(.title3).foregroundColor(Velvet.Color.primary)
                    Text("You reached \(milestone.title)")
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            Button(action: dismiss) {
                Image(systemName: "xmark").foregroundColor(Velvet.Color.muted).frame(width: 32, height: 32)
            }
            .accessibilityLabel("Dismiss")
            .accessibilityIdentifier("milestoneDismiss")
        }
        .padding(14)
        .velvetCard(radius: Velvet.Shape.hero / 1.4)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("milestoneBanner")
    }
}
