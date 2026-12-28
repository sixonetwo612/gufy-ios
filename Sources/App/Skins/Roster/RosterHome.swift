import SwiftUI

// Roster: Home, a character-select screen. One era's figure stands big on a ground line, the eras next to it
// small and dim behind. Under the line: the era's logo, a Play button, the tracker counts as bars (else the song
// count) and page dots. Swipe sideways to pick another era. A bar at the foot holds the mini-player and the
// Home / Library / Search row.
struct RosterHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @Environment(\.stillLook) private var still
    @State private var index = 0
    /// How far the finger has dragged the row of figures (points).
    @State private var drag: CGFloat = 0
    @State private var started = false
    /// The screen's width, to tell narrow phones apart.
    @State private var width: CGFloat = 0
    // Facts for every era, read once when Home appears (never in body).
    @State private var facts: [String: EraFacts] = [:]

    private var current: HomeEra? {
        model.eras.indices.contains(index) ? model.eras[index] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let item = current {
                header(item)
                stage(item)
                groundLine(accent: RosterStyle.accent(item.era.tint))
                info(item)
            } else {
                Spacer()
                Text("Nothing here yet. Add music and each era stands here as a figure.")
                    .font(RosterStyle.text(15)).foregroundStyle(RosterStyle.dim)
                    .padding(.horizontal, RosterStyle.edge)
                Spacer()
            }
            bar
        }
        .foregroundStyle(.white)
        .background { RosterBackdrop(era: current?.era ?? .sample, veil: 0.55, darkBelow: true).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task {
            guard !thumbnail else { return }
            if !started {
                started = true
                if let i = model.eras.firstIndex(where: { $0.isPlaying }) { index = i }
            }
            facts = model.tracker()
            await model.prepareTracker()
            guard !Task.isCancelled else { return }
            facts = model.tracker()
        }
    }

    // MARK: header

    private func header(_ item: HomeEra) -> some View {
        let released = facts[item.id]?.released?.text ?? item.year.map { String($0) }
        let nameRow = HStack(alignment: .top) {
            Text(model.artistName)
                .font(RosterStyle.text(20, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text("Era \(index + 1) of \(model.eras.count)").font(RosterStyle.num(13))
                if let released {
                    Text(released).font(RosterStyle.num(13)).foregroundStyle(RosterStyle.dim)
                }
            }
        }
        .accessibilityElement(children: .combine)
        return HStack(alignment: .top, spacing: 10) {
            nameRow
            SkinShelfButton(model: model) { doorIcon("cube") }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
        }
        .padding(.horizontal, RosterStyle.edge).padding(.top, 12)
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .bold))
            .frame(width: 40, height: 40)
            .overlay(Rectangle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
    }

    // MARK: the figures

    /// The figures in a row: the chosen one big and lit, the others smaller and dimmer the further they are.
    private func stage(_ item: HomeEra) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let step = w * 0.62
            ZStack {
                ForEach(max(0, index - 2)...min(model.eras.count - 1, index + 2), id: \.self) { i in
                    let rel = Double(i - index) + Double(drag / step)
                    let away = min(1, abs(rel))
                    RosterFigure(era: model.eras[i].era)
                        .frame(width: w * 0.8, height: h)
                        .scaleEffect(1 - 0.35 * away, anchor: .bottom)
                        .brightness(-0.55 * away)
                        .opacity(1 - 0.25 * away)
                        .offset(x: CGFloat(rel) * step)
                        .shadow(color: .black.opacity(saverLook || away > 0.5 ? 0 : 0.5), radius: 10, y: 4)
                }
            }
            .frame(width: w, height: h)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { drag = $0.translation.width }
                    .onEnded { value in
                        let moved = value.predictedEndTranslation.width
                        settle(by: moved < -step / 2 ? 1 : (moved > step / 2 ? -1 : 0))
                    }
            )
            .onTapGesture { model.openAlbum(item.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.era.title), era \(index + 1) of \(model.eras.count)")
        .accessibilityHint("Swipe up or down to change era. Double tap to open the album.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: settle(by: 1)
            case .decrement: settle(by: -1)
            @unknown default: break
            }
        }
        .accessibilityAddTraits(.isButton)
    }

    /// Moves to the next or previous era (or stays) and lets go of the drag. No animation when the screen is still.
    private func settle(by step: Int) {
        let target = min(model.eras.count - 1, max(0, index + step))
        let apply = {
            index = target
            drag = 0
        }
        if still {
            apply()
        } else {
            withAnimation(.easeOut(duration: 0.2), apply)
        }
    }

    // MARK: the ground line and what stands on it

    private func groundLine(accent: Color) -> some View {
        ZStack {
            Rectangle().fill(accent.opacity(0.35)).frame(height: 1)
            Rectangle().fill(accent).frame(width: 132, height: 3)
        }
        .frame(height: 3)
    }

    private func info(_ item: HomeEra) -> some View {
        let accent = RosterStyle.accent(item.era.tint)
        let rows = RosterStats.rows(facts[item.id])
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                RosterLogo(era: item.era, width: 190, height: 56)
                Spacer(minLength: 0)
                playButton(item, accent: accent)
                    .frame(maxWidth: 190)
            }
            .padding(.top, 12)
            Group {
                if rows.isEmpty {
                    Text(RosterStyle.songs(item.songCount)).font(RosterStyle.num(13)).foregroundStyle(RosterStyle.dim)
                } else {
                    RosterStatBars(rows: rows, accent: accent, rowHeight: 20)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            dots(accent: accent)
        }
        .padding(.horizontal, RosterStyle.edge)
    }

    /// "Play <era>". On narrow phones, just "Play" when the whole name does not fit (VoiceOver still says it all).
    @ViewBuilder private func playButton(_ item: HomeEra, accent: Color) -> some View {
        let full = "Play \(item.era.title)"
        if SkinNarrow.isNarrow(width) {
            ViewThatFits(in: .horizontal) {
                eraButton(item, title: full, label: full, accent: accent)
                eraButton(item, title: "Play", label: full, accent: accent)
            }
        } else {
            eraButton(item, title: full, label: full, accent: accent)
        }
    }

    private func eraButton(_ item: HomeEra, title: String, label: String, accent: Color) -> some View {
        RosterButton(title: title, icon: "play.fill", filled: false, accent: accent,
                     id: "rosterPlayEra") { model.playEra(item.id) }
            .accessibilityLabel(label)
    }

    /// Up to five dots around the chosen era; the chosen one is a long bar in the accent.
    private func dots(accent: Color) -> some View {
        let total = model.eras.count
        let first = max(0, min(index - 2, total - 5))
        let last = min(total - 1, first + 4)
        return HStack(spacing: 6) {
            ForEach(first...max(first, last), id: \.self) { i in
                Capsule().fill(i == index ? accent : Color.white.opacity(0.35))
                    .frame(width: i == index ? 18 : 5, height: 5)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    // MARK: the bar: mini-player on top, the three places under it

    private var bar: some View {
        let accent = RosterStyle.accent((model.playing ?? current?.era)?.tint)
        return GlassPanel(corner: 30) {
            VStack(spacing: 0) {
                if let era = model.playing, let song = model.playingSong {
                    HStack(spacing: 0) {
                        SkinHomeMiniOpen(model: model) {
                            HStack(spacing: 12) {
                                SkinStillCover(era: era, contentMode: .fill)
                                    .frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(song.title).font(RosterStyle.text(15, .semibold)).lineLimit(1)
                                    Text(song.credit).font(RosterStyle.text(11))
                                        .foregroundStyle(RosterStyle.dim).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .frame(minHeight: 44)
                        }
                        SkinHomePlayPause(model: model, color: .white, size: 20)
                    }
                    .padding(.leading, 14).padding(.trailing, 6)
                    Rectangle().fill(RosterStyle.hair).frame(height: 1).padding(.horizontal, 14)
                }
                SkinHomeTabRow(model: model, font: RosterStyle.text(11, .medium), on: accent,
                               off: Color.white.opacity(0.75))
                    .padding(.horizontal, 8)
            }
            .padding(.vertical, 4)
            // nearly opaque, so nothing shows through behind the labels
            .background(RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill((saverLook ? Color.black : RosterStyle.ground).opacity(0.88)))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .padding(.top, 4)
    }
}
