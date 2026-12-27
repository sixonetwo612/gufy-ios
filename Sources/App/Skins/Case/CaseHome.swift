import SwiftUI

// Case: Home. A tower of spines, newest on top. Row height grows with the song count, the logo sits on the left,
// the count on the right. The playing era is pulled out of the tower (the signature, slides out in 220 ms).
// Right edge: a year strip you can drag to jump through the tower.
// Not built: pinch to squash the tower, the "pull a spine sideways to peek" drag.
// The dock at the bottom holds the mini-player and the Home / Library / Search row (the app's own bar is hidden here).
struct CaseHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @Environment(\.scenePhase) private var scenePhase
    @State private var pulled = false
    @State private var scrubY: CGFloat? = nil

    private static let leftGutter: CGFloat = 70
    private static let rightGutter: CGFloat = 43
    private static let coverWidth: CGFloat = 90

    /// 44 pt for a one-song era up to 72 pt for the biggest.
    private func height(_ e: HomeEra) -> CGFloat {
        let f = (Double(max(0, e.songCount - 1)) / 238).squareRoot()
        return CGFloat(44 + 28 * min(1, f))
    }

    /// The spine slide-out may only animate when the Saver / Reduce Motion / pause rules allow it.
    private var mayAnimate: Bool {
        StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: model.isPlaying,
                             sceneActive: scenePhase == .active, thumbnail: thumbnail)
    }

    private var scene: SkinEraArt { model.playing ?? model.eras.first?.era ?? .sample }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.eras) { item in row(item) }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
                scrubber(proxy: proxy)
                    .padding(.trailing, 10)
                    .padding(.vertical, 8)
            }
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        }
        .foregroundStyle(CaseStyle.ink)
        .background {
            ZStack {
                if saverLook {
                    Color.black
                } else {
                    CaseStyle.dark(scene.tint, level: 0.07)
                    SkinArtView(era: scene, slot: .scene, contentMode: .fill)
                        .opacity(0.9)
                    CaseStyle.dark(scene.tint, level: 0.07).opacity(0.5)
                }
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(!thumbnail)
        .fxMarker(.motion, active: mayAnimate)
        .onAppear {
            if mayAnimate { withAnimation(.easeOut(duration: 0.22)) { pulled = true } }
            else { pulled = true }
        }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            // name and counts on one line; on a narrow phone the counts move under the name
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    nameText
                    Spacer(minLength: 12)
                    countText
                }
                VStack(alignment: .leading, spacing: 0) {
                    nameText
                    countText
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            SkinShelfButton(model: model) { doorIcon("cube") }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    private var nameText: some View {
        Text(model.artistName)
            .font(CaseStyle.font(28, .bold)).lineLimit(1).minimumScaleFactor(0.6)
    }

    private var countText: some View {
        Text("\(model.eras.count) eras, \(CaseStyle.count(model.totalSongs)) songs")
            .font(CaseStyle.font(13)).foregroundStyle(CaseStyle.ink.opacity(0.85)).lineLimit(1)
    }

    // a square-cornered box, like the end of a case
    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 18))
            .frame(width: 36, height: 36)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(CaseStyle.ink.opacity(0.5), lineWidth: 1))
    }

    // MARK: one spine

    private func row(_ item: HomeEra) -> some View {
        let out = item.isPlaying && pulled
        let h = height(item)
        let base = CaseStyle.dark(item.era.tint, level: item.isPlaying ? 0.21 : 0.12)
        return Button { model.openAlbum(item.id) } label: {
            ZStack(alignment: .leading) {
                base
                Rectangle().fill(.black.opacity(0.3)).frame(width: 7)
                HStack(spacing: 8) {
                    SkinArtView(era: item.era, slot: .logo, skin: CaseStyle.look, titleSize: 17)
                        .frame(maxWidth: 170, maxHeight: min(34, h - 6), alignment: .leading)
                    Spacer(minLength: 4)
                    Text("\(item.songCount)")
                        .font(CaseStyle.font(13, .medium).monospacedDigit())
                        .foregroundStyle(out ? CaseStyle.accent(item.era.tint) : CaseStyle.ink.opacity(0.62))
                }
                .padding(.leading, 20).padding(.trailing, 14)
            }
            .frame(height: h)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(out ? 0.9 : 0.22)).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.5)).frame(height: 1) }
            .shadow(color: .black.opacity(out ? 0.6 : 0), radius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, out ? 0 : Self.leftGutter)
        .padding(.trailing, Self.rightGutter + (out ? Self.coverWidth : 0))
        .overlay(alignment: .trailing) {
            // the edge of the cover shows where the case left the tower
            if item.isPlaying {
                SkinArtView(era: item.era, slot: .cover, contentMode: .fill)
                    .frame(width: Self.coverWidth, height: h)
                    .clipped()
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.9)).frame(height: 1) }
                    .padding(.trailing, Self.rightGutter)
                    .opacity(pulled ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .id(item.id)
        .accessibilityLabel("\(item.era.albumTitle), \(item.songCount) songs")
        .accessibilityIdentifier("caseEra.\(item.id)")
    }

    // MARK: year strip

    private struct Mark { var year: Int; var f: CGFloat; var label: Bool }
    private struct Pos { var id: String; var year: Int?; var f: CGFloat }

    /// Where each era's top sits, as a fraction of the whole tower.
    private func positions() -> [Pos] {
        let hs = model.eras.map { height($0) }
        let total = max(1, hs.reduce(0, +))
        var y: CGFloat = 0
        var out: [Pos] = []
        for (e, h) in zip(model.eras, hs) { out.append(Pos(id: e.id, year: e.year, f: y / total)); y += h }
        return out
    }

    /// The first era of each year, flagged when there is room for a printed label.
    private func yearMarks(_ pos: [Pos]) -> [Mark] {
        var seen = Set<Int>()
        var marks: [Mark] = []
        var lastLabel: CGFloat = -1
        for p in pos {
            guard let yr = p.year, seen.insert(yr).inserted else { continue }
            let room = p.f - lastLabel > 0.07 && p.f < 0.93
            if room { lastLabel = p.f }
            marks.append(Mark(year: yr, f: p.f, label: room))
        }
        return marks
    }

    private func scrubber(proxy: ScrollViewProxy) -> some View {
        let pos = positions()
        let marks = yearMarks(pos)
        let accent = CaseStyle.accent(scene.tint)
        return GeometryReader { geo in
            let H = geo.size.height
            ZStack(alignment: .topLeading) {
                if still {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(saverLook ? Color.black : CaseStyle.dark(scene.tint, level: 0.12))
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.ultraThinMaterial).fxMarker(.blur)
                }
                RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1)
                ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                    Rectangle().fill(CaseStyle.ink.opacity(0.7)).frame(width: 4, height: 1)
                        .position(x: 2, y: m.f * H)
                    if m.label {
                        Text(String(m.year))
                            .font(CaseStyle.font(11, .medium).monospacedDigit())
                            .fixedSize()
                            .rotationEffect(.degrees(-90))
                            .position(x: 13, y: m.f * H + 16)
                    }
                }
                if let y = scrubY {
                    Capsule().fill(accent).frame(width: 4, height: 36)
                        .shadow(color: saverLook ? .clear : accent, radius: 6)
                        .position(x: 18, y: min(max(18, y), H - 18))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    scrubY = v.location.y
                    let f = min(1, max(0, v.location.y / max(1, H)))
                    if let hit = pos.last(where: { $0.f <= f }) { proxy.scrollTo(hit.id, anchor: .top) }
                }
                .onEnded { _ in scrubY = nil })
        }
        .frame(width: 22)
        .frame(maxHeight: 560)
        .accessibilityHidden(true)
    }

    // MARK: dock: mini player and the Home / Library / Search row

    @ViewBuilder private func panel<Inner: View>(@ViewBuilder _ makeInner: () -> Inner) -> some View {
        let inner = makeInner()
        if still {
            inner.background {
                ZStack {
                    RoundedRectangle(cornerRadius: 34, style: .continuous).fill(saverLook ? Color.black : CaseStyle.dark(scene.tint, level: 0.12))
                    RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1)
                }
            }
        } else {
            GlassPanel(corner: 34) { inner }.fxMarker(.blur)
        }
    }

    private var dock: some View {
        VStack(spacing: 6) {
            if let era = model.playing, let song = model.playingSong {
                panel {
                    HStack(spacing: 12) {
                        SkinHomeMiniOpen(model: model) {
                            HStack(spacing: 12) {
                                SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(song.title).font(CaseStyle.font(15, .semibold)).lineLimit(1)
                                    Text(era.albumTitle).font(CaseStyle.font(11, .medium))
                                        .foregroundStyle(CaseStyle.ink.opacity(0.7)).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                            }
                        }
                        SkinHomePlayPause(model: model, color: CaseStyle.ink, size: 20)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                }
            }
            panel {
                SkinHomeTabRow(model: model, font: CaseStyle.font(11, .medium),
                               on: CaseStyle.accent(scene.tint), off: CaseStyle.ink.opacity(0.7))
                    .padding(.horizontal, 10).padding(.vertical, 2)
            }
        }
        .foregroundStyle(CaseStyle.ink)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
