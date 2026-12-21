import SwiftUI

// Roster: Now Playing. The era's figure stands over the scene on the right, the tracker counts as bars at the
// left, the era logo on top. A solid tinted card at the bottom holds the song, its progress, the buttons and the
// next song. Hold the background to change the look.
struct RosterNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @Environment(\.stillLook) private var still
    // The tracker's facts, read once per song (never in body).
    @State private var facts: EraFacts?

    var body: some View {
        let accent = RosterStyle.accent(model.era.tint)
        VStack(spacing: 0) {
            stage(accent: accent)
            card(accent: accent)
        }
        .foregroundStyle(.white)
        .background { RosterBackdrop(era: model.era, veil: 0.35).ignoresSafeArea() }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
        .task(id: "\(model.song?.id ?? "")|\(model.era.albumTitle)") {
            guard !thumbnail else { return }
            facts = model.tracker()
            await model.prepareTracker()
            guard !Task.isCancelled else { return }
            facts = model.tracker()
        }
    }

    // MARK: the stage: figure, logo, counts

    private func stage(accent: Color) -> some View {
        let rows = RosterStats.rows(facts)
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RosterFigure(era: model.era)
                    // starts to the right of the stat column (edge + 124 + gap) and below the logo
                    .frame(width: max(120, geo.size.width - RosterStyle.edge - 124 - 12 - 8),
                           height: max(120, geo.size.height - 92))
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
                    .shadow(color: .black.opacity(saverLook ? 0 : 0.5), radius: 10, y: 4)
                RosterLogo(era: model.era, width: 220, height: 80)
                    .padding(.leading, RosterStyle.edge).padding(.top, 12)
                if !rows.isEmpty {
                    RosterStatBars(rows: rows, accent: accent, stacked: true)
                        .frame(width: 124)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(saverLook ? Color.black : RosterStyle.dark(model.era.tint, level: 0.1).opacity(0.75)))
                        .padding(.leading, RosterStyle.edge - 8)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 20)
                }
                HStack(spacing: 0) {
                    topButton("ellipsis", label: "More", id: "skinMore", action: model.actions.openMore)
                    topButton("chevron.down", label: "Close", id: "skinClose", action: model.actions.close)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 8)
            }
        }
    }

    private func topButton(_ icon: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }

    // MARK: the card

    private func card(accent: Color) -> some View {
        let name = (model.song?.title ?? "Nothing playing") + (model.song?.version.map { " [\($0)]" } ?? "")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(RosterStyle.text(22, .bold)).lineLimit(1)
                    Text(model.song?.credit ?? "Pick a song from Home")
                        .font(RosterStyle.text(13)).foregroundStyle(RosterStyle.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                SkinLikeButton(model: model, tint: accent)
            }
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                VStack(spacing: 4) {
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? min(1, max(0, t / model.duration)) : 0,
                                 accent: accent, onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 34)
                    HStack {
                        Text(SkinText.clock(t))
                        Spacer()
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    }
                    .font(RosterStyle.num(11)).foregroundStyle(RosterStyle.dim)
                }
            }
            SkinTransport(model: model, tint: .white, playSize: 56)
                .frame(maxWidth: .infinity)
            nextRow
        }
        .padding(.horizontal, RosterStyle.edge).padding(.top, 16).padding(.bottom, 4)
        .background { cardBackground }
    }

    /// Solid tint; on top a frosted layer only when the screen may blur (not Saver, not Low Power Mode).
    @ViewBuilder private var cardBackground: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
        ZStack {
            if !still { shape.fill(.ultraThinMaterial).fxMarker(.blur) }
            shape.fill(saverLook ? Color.black : RosterStyle.dark(model.era.tint, level: 0.1).opacity(still ? 1 : 0.7))
        }
        .overlay { shape.strokeBorder(RosterStyle.hair, lineWidth: 1) }
        .ignoresSafeArea(edges: .bottom)
    }

    /// "2  Power Trip  4:24"
    @ViewBuilder private var nextRow: some View {
        if let next = model.next {
            Button(action: model.actions.openQueue) {
                HStack(spacing: 12) {
                    if let n = next.number {
                        Text("\(n)").font(RosterStyle.num(13)).foregroundStyle(RosterStyle.dim)
                    }
                    Text(next.title).font(RosterStyle.text(15, .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(SkinText.clock(next.duration)).font(RosterStyle.num(13)).foregroundStyle(RosterStyle.dim)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("skinNextPeek")
        }
    }
}
