import SwiftUI

// X-ray: Home. "Fresh from the tracker": the newest leaks across every era, grouped by the day they surfaced.
// "Still missing": the eras with the most unreleased songs. With no tracker facts at all, the plain era grid.
// A solid bar at the foot holds the mini-player and Home / Library / Search.
struct XrayHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var data = XrayHomeData()

    private var lead: SkinEraArt? { model.playing ?? model.eras.first?.era }

    var body: some View {
        let accent = XrayStyle.accent(lead?.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if data.isEmpty {
                    grid
                } else {
                    fresh
                    missing(accent: accent)
                }
            }
            .padding(.bottom, 170)   // the last row can scroll clear of the bar
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { bar(accent: accent) }
        .foregroundStyle(XrayStyle.ink)
        .background { ground.ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        // the tracker is read once when Home appears (and again when the era list changes), never in body
        .task(id: model.eras.map(\.id)) {
            guard !thumbnail else { return }
            data = XrayHomeData.make(eras: model.eras, facts: model.tracker())
            await model.prepareTracker()
            guard !Task.isCancelled else { return }
            data = XrayHomeData.make(eras: model.eras, facts: model.tracker())
        }
    }

    @ViewBuilder private var ground: some View {
        if saverLook {
            Color.black
        } else if let lead {
            XrayGround(era: lead, veil: 0.6)
        } else {
            XrayStyle.ground
        }
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            title
            Spacer(minLength: 0)
            SkinShelfButton(model: model) { doorIcon("cube.transparent") }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
        }
        .padding(.horizontal, XrayStyle.edge)
        .padding(.top, 12).padding(.bottom, 16)
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20))
            .frame(width: 44, height: 44)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(XrayStyle.ink.opacity(0.35), lineWidth: 1))
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.artistName).font(XrayStyle.text(28, .semibold)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.6)
            Text(data.groups.isEmpty ? (model.totalSongs == 1 ? "1 song" : "\(model.totalSongs) songs") : "Fresh from the tracker")
                .font(XrayStyle.text(17)).foregroundStyle(XrayStyle.dim)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: fresh from the tracker

    @ViewBuilder private var fresh: some View {
        ForEach(data.groups) { group in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(group.date.text).font(XrayStyle.text(17, .semibold))
                    Text(group.items.count == 1 ? "1 surfaced" : "\(group.items.count) surfaced")
                        .font(XrayStyle.text(12)).foregroundStyle(XrayStyle.dim)
                }
                .padding(.bottom, 4)
                ForEach(group.items) { item in leak(item) }
            }
            .padding(.horizontal, XrayStyle.edge)
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder private func leak(_ item: XrayHomeData.Item) -> some View {
        let era = model.eras.first { $0.id == item.eraID }
        Button { model.openAlbum(item.eraID) } label: {
            HStack(spacing: 12) {
                if let era { thumb(era.era, side: 48) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.song.title).font(XrayStyle.text(15, .semibold)).lineLimit(1)
                    if !item.song.detail.isEmpty {
                        Text(item.song.detail).font(XrayStyle.mono(11)).foregroundStyle(XrayStyle.dim).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if let era { Text(era.era.title).font(XrayStyle.text(12, .medium)).foregroundStyle(XrayStyle.dim).lineLimit(1).frame(maxWidth: 110, alignment: .trailing) }
            }
            .frame(minHeight: 60)
            .overlay(alignment: .top) { Rectangle().fill(XrayStyle.hair).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("xray.leak.\(item.id)")
    }

    // MARK: still missing

    @ViewBuilder private func missing(accent: Color) -> some View {
        if !data.missing.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Still missing").font(XrayStyle.text(17, .semibold))
                    .padding(.top, 8).padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(data.missing) { item in
                    if let era = model.eras.first(where: { $0.id == item.id }) {
                        Button { model.openAlbum(era.id) } label: {
                            HStack(spacing: 12) {
                                thumb(era.era, side: 56)
                                Text(era.era.title).font(XrayStyle.text(17, .semibold)).lineLimit(1)
                                Spacer(minLength: 6)
                                VStack(alignment: .trailing, spacing: 0) {
                                    Text("\(item.count)").font(XrayStyle.text(28, .semibold)).tracking(-0.6)
                                        .monospacedDigit().foregroundStyle(accent)
                                    Text("unreleased").font(XrayStyle.text(12)).foregroundStyle(XrayStyle.dim)
                                }
                            }
                            .frame(minHeight: 72)
                            .overlay(alignment: .top) { Rectangle().fill(XrayStyle.hair).frame(height: 1) }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(era.era.title), \(item.count) unreleased")
                        .accessibilityIdentifier("xray.missing.\(era.id)")
                    }
                }
            }
            .padding(.horizontal, XrayStyle.edge)
        }
    }

    // MARK: the era grid (no tracker facts)

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 20) {
            ForEach(model.eras) { item in
                Button { model.openAlbum(item.id) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay { SkinStillCover(era: item.era, contentMode: .fill) }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(XrayStyle.hair, lineWidth: 1))
                        Text(item.era.title).font(XrayStyle.text(15, .semibold)).lineLimit(1)
                        Text(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")
                            .font(XrayStyle.text(12)).foregroundStyle(XrayStyle.dim)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.era.title), \(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")")
                .accessibilityIdentifier("xray.\(item.id)")
            }
        }
        .padding(.horizontal, XrayStyle.edge)
        .overlay {
            if model.eras.isEmpty {
                Text("Nothing here yet. Add music and each album shows up here.")
                    .font(XrayStyle.text(15)).foregroundStyle(XrayStyle.dim).padding(.top, 60)
            }
        }
    }

    // MARK: bits

    /// A small square cover, cropped (never stretched).
    private func thumb(_ era: SkinEraArt, side: CGFloat) -> some View {
        SkinStillCover(era: era, contentMode: .fill)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(XrayStyle.hair, lineWidth: 1))
            .accessibilityHidden(true)
    }

    // MARK: the bar: mini-player on top, the three places under it

    private func bar(accent: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: 0) {
            if let era = model.playing, let song = model.playingSong {
                HStack(spacing: 0) {
                    SkinHomeMiniOpen(model: model) {
                        HStack(spacing: 12) {
                            thumb(era, side: 44)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title).font(XrayStyle.text(15, .semibold)).lineLimit(1)
                                Text(song.credit).font(XrayStyle.text(12)).foregroundStyle(XrayStyle.dim).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .frame(minHeight: 44)
                    }
                    SkinHomePlayPause(model: model, color: XrayStyle.ink, size: 20)
                }
                .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 4)
                Rectangle().fill(XrayStyle.hair).frame(height: 1).padding(.horizontal, 14)
            }
            SkinHomeTabRow(model: model, font: XrayStyle.text(11, .medium), on: accent, off: XrayStyle.ink.opacity(0.7))
                .padding(.horizontal, 8)
        }
        .padding(.vertical, 4)
        .background(shape.fill(saverLook ? Color.black : XrayStyle.ground.opacity(0.96)))
        .overlay(shape.strokeBorder(XrayStyle.hair, lineWidth: 1))
        .foregroundStyle(XrayStyle.ink)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
