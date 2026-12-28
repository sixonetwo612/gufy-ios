import SwiftUI

// Case: Now Playing. The open case (cover with its turned-logo spine), title, song-shape bar, transport, next peek.
// Above the case: up to two neighbour ribbons (the eras next to this one on Home), tap one to open that album.
struct CaseNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        let accent = CaseStyle.accent(model.era.tint)
        let around = model.neighbours()
        GeometryReader { geo in
            // the ribbons take height from the cover; show fewer of them rather than shrink the cover under 170
            let shown = ribbons(around, room: geo.size.height - 420)
            let used = shown.enumerated().reduce(CGFloat(0)) { $0 + ribbonHeight($1.offset, of: shown.count) }
            // the cover shrinks on short phones so everything fits
            let side = min(300, max(170, geo.size.height - (shown.isEmpty ? 420 : 400) - used), geo.size.width - CaseOpenCase.spine - 48)
            VStack(spacing: 0) {
                topBar
                // ribbons hang right under the buttons; without them the case is centred in the free room
                Spacer(minLength: 8).frame(maxHeight: shown.isEmpty ? .infinity : 8)
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                    CaseRibbon(item: item, height: ribbonHeight(i, of: shown.count), openAlbum: model.actions.openAlbum)
                }
                CaseOpenCase(era: model.era, side: side)
                Spacer(minLength: 8)
                meta
                    .padding(.horizontal, 32)
                    .padding(.bottom, 10)
                controls(accent: accent, narrow: SkinNarrow.isNarrow(geo.size.width))
                    .padding(.horizontal, 16)
                GlassPanel(corner: 30) {
                    SkinNextPeek(next: model.next, font: CaseStyle.font(15, .semibold), action: model.actions.openQueue)
                        .padding(.horizontal, 18)
                }
                .opacity(model.next == nil ? 0 : 1)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
            .foregroundStyle(CaseStyle.ink)
            .frame(width: geo.size.width)
        }
        .background(CaseBackdrop(era: model.era))
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    /// The nearest is always the last one; the farther one is the first.
    private func ribbonHeight(_ index: Int, of count: Int) -> CGFloat {
        index == count - 1 ? CaseRibbon.nearHeight : CaseRibbon.farHeight
    }

    /// As many ribbons as leave the cover at least 170 pt (the nearest ones win).
    private func ribbons(_ around: [HomeEra], room: CGFloat) -> [HomeEra] {
        var list = around
        while !list.isEmpty {
            let total = list.enumerated().reduce(CGFloat(0)) { $0 + ribbonHeight($1.offset, of: list.count) }
            if room - total >= 170 { return list }
            list.removeFirst()
        }
        return []
    }

    private var topBar: some View {
        HStack {
            GlassCircleButton(systemImage: "chevron.down", size: 44, label: "Close", id: "skinClose",
                              action: model.actions.close)
            Spacer()
            GlassCircleButton(systemImage: "ellipsis", size: 44, label: "More", id: "skinMore",
                              action: model.actions.openMore)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    /// Title, credit line and the flat name logo (only when the era has one).
    private var meta: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(model.song?.title ?? "Nothing playing")
                        .font(CaseStyle.font(22, .bold)).lineLimit(1)
                    if let v = model.song?.version {
                        Text(v).font(CaseStyle.font(11, .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                    }
                }
                Text(model.song?.credit ?? "")
                    .font(CaseStyle.font(13)).foregroundStyle(CaseStyle.ink.opacity(0.78)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.era.source(.logo) == .logo {
                SkinArtView(era: model.era, slot: .logo, skin: CaseStyle.look)
                    .frame(maxWidth: 90, maxHeight: 58)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 58, alignment: .top)
    }

    /// One glass panel: shape bar, times, heart and transport.
    private func controls(accent: Color, narrow: Bool) -> some View {
        GlassPanel(corner: 30) {
            VStack(spacing: 6) {
                SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                    VStack(spacing: 6) {
                        SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                                     style: .mirror, accent: accent, barCount: 72,
                                     onSeek: { model.actions.seek($0 * model.duration) })
                            .frame(height: 48)
                        HStack {
                            Text(SkinText.clock(t))
                            Spacer()
                            Text(SkinText.remaining(elapsed: t, duration: model.duration))
                        }
                        .overlay { Text(detail).lineLimit(1).minimumScaleFactor(0.8) }
                        .font(CaseStyle.font(11, .medium).monospacedDigit())
                        .foregroundStyle(CaseStyle.ink.opacity(0.8))
                    }
                }
                // Transport stays centred; heart left and AirPlay right, over it, so the row never grows wider than the panel.
                // On narrow phones they would crowd Previous and Next, so all five share one row.
                if narrow {
                    SkinTransport(model: model, tint: .white, playSize: 72, spreadAccent: accent)
                } else {
                    ZStack {
                        SkinTransport(model: model, tint: .white, playSize: 72)
                        HStack {
                            SkinLikeButton(model: model, tint: accent)
                            Spacer()
                            SkinAirPlay(accent: accent)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    /// "140 BPM, FLAC 16-bit 44.1 kHz" in the middle of the times row.
    private var detail: String {
        var parts: [String] = []
        if let bpm = model.song?.bpm { parts.append("\(Int(bpm.rounded())) BPM") }
        if let q = model.song?.quality { parts.append(q) }
        return parts.joined(separator: ", ")
    }
}
