import SwiftUI

// Time: Home. The eras newest first on one rail: the year on the left, then the cover, logo, "released" line and
// counts, with dated events as notes between them. The playing era has a big lit marker and a "Playing" chip.
// The header says what happened "on this day" in an earlier year, else shows the artist and their years.
struct TimeHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var facts: [String: EraFacts] = [:]
    @State private var memory: DayMemory?
    @State private var today: (month: Int, day: Int)?

    private static let yearWidth: CGFloat = 60
    private static let railWidth: CGFloat = 28

    var body: some View {
        let tint = (model.playing ?? model.eras.first?.era)?.tint
        let accent = TimeStyle.accent(tint)
        let ground = saverLook ? Color.black : TimeStyle.ground(tint)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header(accent: accent)
                ForEach(Array(model.eras.enumerated()), id: \.element.id) { i, item in
                    let prev = i > 0 ? year(of: model.eras[i - 1]) : nil
                    era(item, showYear: year(of: item) != prev, accent: accent, ground: ground)
                    if let e = note(for: item) { noteRow(e) }
                }
                if model.eras.isEmpty { empty }
            }
            .padding(.bottom, 170)   // the last era can scroll clear of the bar
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { bar(accent: accent, ground: ground) }
        .foregroundStyle(TimeStyle.ink)
        .background { ground.ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        .task(id: model.eras.map(\.id).joined(separator: ",")) {
            guard !thumbnail else { return }
            facts = model.tracker()
            await model.prepareTracker()          // the saved tracker copies may still be on disk only
            guard !Task.isCancelled else { return }
            facts = model.tracker()
            let now = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            if let y = now.year, let m = now.month, let d = now.day {
                today = (m, d)
                memory = TrackerFacts.onThisDay(month: m, day: d, year: y,
                                                eras: model.eras.compactMap { facts[$0.id] })
            }
        }
    }

    // MARK: header

    /// The era's year on the rail: its release date's year, else the album year; nil when neither is known.
    private func year(of item: HomeEra) -> Int? { facts[item.id]?.released?.year ?? item.year }

    private func header(accent: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            title(accent: accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                SkinShelfButton(model: model) { doorIcon("cube", accent: accent) }
                SkinMadeForYouButton(model: model) { doorIcon("sparkles", accent: accent) }
            }
        }
        .padding(.leading, Self.yearWidth + Self.railWidth).padding(.trailing, 16)
        .padding(.top, 16).padding(.bottom, 20)
    }

    private func doorIcon(_ symbol: String, accent: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(accent)
    }

    private func title(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let memory, let today {
                Text("On this day, \(Calendar.current.monthSymbols[today.month - 1]) \(today.day)")
                    .font(TimeStyle.text(13))
                Text(memory.yearsAgo == 1 ? "1 year ago" : "\(memory.yearsAgo) years ago")
                    .font(TimeStyle.year(34)).tracking(0.3)
                Text(leakLine(memory))
                    .font(TimeStyle.text(13)).foregroundStyle(accent)
            } else {
                Text(model.artistName)
                    .font(TimeStyle.year(40)).tracking(0.3).lineLimit(1).minimumScaleFactor(0.6)
                if let span = yearSpan {
                    Text(span).font(TimeStyle.text(13)).foregroundStyle(TimeStyle.dim)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "If We being real [V1] leaked, in 2024."
    private func leakLine(_ m: DayMemory) -> String {
        let version = m.song.versionLabel.isEmpty ? "" : " [\(m.song.versionLabel)]"
        guard let year = m.song.leaked?.year else { return "\(m.song.title)\(version) leaked." }
        return "\(m.song.title)\(version) leaked, in \(year)."
    }

    /// "2019 to 2024", or one year; nil when no era has a year.
    private var yearSpan: String? {
        let years = model.eras.compactMap { year(of: $0) }
        guard let lo = years.min(), let hi = years.max() else { return nil }
        return lo == hi ? String(lo) : "\(lo) to \(hi)"
    }

    // MARK: one era

    private func era(_ item: HomeEra, showYear: Bool, accent: Color, ground: Color) -> some View {
        let f = facts[item.id]
        let size: CGFloat = item.isPlaying ? 112 : 84
        return HStack(alignment: .top, spacing: 0) {
            Text(showYear ? (year(of: item).map { String($0) } ?? "") : "")
                .font(TimeStyle.year(30)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.white.opacity(0.55))
                .frame(width: Self.yearWidth, alignment: .trailing)
            railCell(dot: item.isPlaying ? 18 : 9, filled: item.isPlaying, accent: accent, ground: ground)
            Button { model.openAlbum(item.id) } label: {
                HStack(alignment: .top, spacing: 12) {
                    SkinArtView(era: item.era, slot: .cover, contentMode: .fill)
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay {
                            if item.isPlaying {
                                RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(accent, lineWidth: 2)
                            }
                        }
                        .overlay(alignment: .bottomLeading) {
                            if item.isPlaying {
                                Text("Playing").font(TimeStyle.text(11, .medium)).foregroundStyle(TimeStyle.ink)
                                    .padding(.horizontal, 10).frame(minHeight: 22)
                                    .background(Capsule().fill(ground.opacity(0.9)))
                                    .overlay(Capsule().strokeBorder(accent.opacity(0.6), lineWidth: 1))
                                    .padding(6)
                            }
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        SkinArtView(era: item.era, slot: .logo, skin: TimeStyle.look, titleSize: 22)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 40)
                        // with no logo and no date this would only repeat the name above
                        if f?.released != nil || item.era.source(.logo) == .logo {
                            Text(releaseLine(item, facts: f)).font(TimeStyle.text(12))
                                .foregroundStyle(TimeStyle.ink.opacity(0.92))
                        }
                        Text(countsLine(item, facts: f)).font(TimeStyle.text(12)).foregroundStyle(TimeStyle.dim)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.trailing, 14).padding(.bottom, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("time.\(item.id)")
        }
    }

    /// The line of rail with a dot at its top; rows touch, so the lines join into one rail.
    private func railCell(dot: CGFloat, filled: Bool, accent: Color, ground: Color) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.28)).frame(width: 1).frame(maxHeight: .infinity)
            Circle().fill(filled ? accent : ground)
                .overlay(Circle().strokeBorder(filled ? accent.opacity(0.4) : Color.white.opacity(0.75),
                                               lineWidth: filled ? 4 : 2).padding(filled ? -4 : 0))
                .frame(width: dot, height: dot)
                .padding(.top, 8)
        }
        .frame(width: Self.railWidth)
        .frame(maxHeight: .infinity)
    }

    /// "Feb 16, 2024 2093 officially released" when the release date is known, else just the era's name.
    private func releaseLine(_ item: HomeEra, facts: EraFacts?) -> String {
        guard let date = facts?.released else { return item.era.title }
        return "\(date.text) \(item.era.title) officially released"
    }

    /// "50 full songs, 55 still unreleased" when the tracker has both counts, else "N songs".
    private func countsLine(_ item: HomeEra, facts: EraFacts?) -> String {
        if let full = facts?.tally.full, let missing = facts?.tally.unreleased {
            return "\(full) full \(full == 1 ? "song" : "songs"), \(missing) still unreleased"
        }
        return item.songCount == 1 ? "1 song" : "\(item.songCount) songs"
    }

    // MARK: notes between eras

    /// One dated event of the era that is not its release: the latest one.
    private func note(for item: HomeEra) -> DatedEvent? {
        guard let f = facts[item.id] else { return nil }
        return f.events.filter { $0.date != f.released }.max { $0.date < $1.date }
    }

    private func noteRow(_ e: DatedEvent) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: Self.yearWidth, height: 1)
            ZStack(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.28)).frame(width: 1).frame(maxHeight: .infinity)
                Circle().fill(Color.white.opacity(0.6)).frame(width: 5, height: 5).padding(.top, 6)
            }
            .frame(width: Self.railWidth).frame(maxHeight: .infinity)
            (Text(e.date.text).foregroundStyle(TimeStyle.ink).fontWeight(.medium)
                + Text(" \(e.text)").foregroundStyle(TimeStyle.dim))
                .font(TimeStyle.text(12)).lineLimit(2)
                .padding(.trailing, 16).padding(.bottom, 14)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        Text("Nothing here yet. Add music and each album lands on the timeline in its year.")
            .font(TimeStyle.text(15)).foregroundStyle(TimeStyle.dim)
            .padding(.leading, Self.yearWidth + Self.railWidth).padding(.trailing, 16).padding(.top, 40)
    }

    // MARK: the bar: mini-player on top, the three places under it

    private func bar(accent: Color, ground: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: 0) {
            if let era = model.playing, let song = model.playingSong {
                HStack(spacing: 0) {
                    SkinHomeMiniOpen(model: model) {
                        HStack(spacing: 12) {
                            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(TimeText.title(song)).font(TimeStyle.text(14, .semibold)).lineLimit(1)
                                Text(era.title).font(TimeStyle.text(12)).foregroundStyle(TimeStyle.dim).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .frame(minHeight: 44)
                    }
                    SkinHomePlayPause(model: model, color: TimeStyle.ink, size: 20)
                }
                .padding(.leading, 12).padding(.trailing, 6)
                Rectangle().fill(TimeStyle.hair).frame(height: 1).padding(.horizontal, 14)
            }
            SkinHomeTabRow(model: model, font: TimeStyle.text(11, .medium), on: accent, off: TimeStyle.ink.opacity(0.7))
                .padding(.horizontal, 8)
        }
        .padding(.vertical, 4)
        .background(shape.fill(ground))
        .overlay(shape.strokeBorder(TimeStyle.hair, lineWidth: 1))
        .padding(.horizontal, 12).padding(.bottom, 6)
        .modifier(SkinBarGround(ground: ground))
    }
}
