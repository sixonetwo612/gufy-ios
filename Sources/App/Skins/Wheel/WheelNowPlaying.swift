import SwiftUI

// Wheel: Now Playing. The song-shape bar bent into a ring around a round cover (it spins slowly while
// playing), the era's pendant sitting on the ring's top, then logo, title, a small facts panel,
// transport, and the next-song peek (tap opens the queue).
struct WheelNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let p = WheelPalette(model.era)
        GeometryReader { geo in
            // The ring shrinks a little on short phones so everything below it still fits.
            let d = max(200, min(306 * geo.size.width / 393, geo.size.height - 430, geo.size.width - 60))
            // Very short phones (home button) also need tighter gaps, or the next song falls off the bottom.
            let short = geo.size.height < 700
            ZStack {
                WheelBackground(era: model.era, palette: p)
                VStack(spacing: 0) {
                    topBar
                    SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                        VStack(spacing: 6) {
                            ring(p, d: d, t: t)
                            times(p, t: t)
                        }
                    }
                    .padding(.top, short ? 14 : 28)
                    Spacer(minLength: 8)
                    titleBlock(p)
                    if let song = model.song { facts(p, song, short: short) }
                    transport(p, short: short)
                    SkinNextPeek(next: model.next, font: wheelFont(14), action: model.actions.openQueue)
                        .padding(.horizontal, 18)
                        .wheelGlass(p, corner: 26)
                        .padding(.horizontal, 12)
                        .padding(.top, short ? 6 : 8)
                        .padding(.bottom, short ? 6 : 0)
                }
                .foregroundStyle(p.ink)
            }
        }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    private var topBar: some View {
        HStack {
            WheelIconButton(systemImage: "chevron.down", label: "Close", id: "skinCloseButton",
                            size: 22, action: model.actions.close)
            Spacer()
            WheelIconButton(systemImage: "ellipsis", label: "More", id: "skinMoreButton",
                            size: 20, action: model.actions.openMore)
        }
        .padding(.horizontal, 12)
    }

    private func ring(_ p: WheelPalette, d: CGFloat, t: Double) -> some View {
        let r = d / 306
        let progress = model.duration > 0 ? min(1, max(0, t / model.duration)) : 0
        return ZStack {
            WheelSpinCover(era: model.era, playing: model.isPlaying)
                .frame(width: d * 0.62 * 0.92, height: d * 0.62 * 0.92)  // fits inside the bars' inner radius
            SkinShapeBar(levels: model.levels, progress: progress, style: .ring, accent: p.accent, barCount: 84,
                         onSeek: { model.actions.seek($0 * model.duration) })
                .frame(width: d, height: d)
        }
        .frame(width: d, height: d)
        // The pendant sits on the ring's start point, a little above the top.
        .overlay(alignment: .top) {
            WheelPendant(era: model.era, size: 76 * r, fallback: false)
                .shadow(color: .black.opacity(0.6), radius: 8, y: 6)
                .offset(y: -48 * r)
                .allowsHitTesting(false)
        }
    }

    private func times(_ p: WheelPalette, t: Double) -> some View {
        HStack {
            Text(SkinText.clock(t))
            Spacer()
            Text(SkinText.remaining(elapsed: t, duration: model.duration))
        }
        .font(wheelFont(12).monospacedDigit())
        .foregroundStyle(p.ink)
        .frame(width: 150)
        // a dark backing so the times read on any art
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(saverLook ? Color.black : p.night.opacity(0.7)))
    }

    private func titleBlock(_ p: WheelPalette) -> some View {
        VStack(spacing: 4) {
            SkinArtView(era: model.era, slot: .logo, skin: WheelSkin.skin, titleSize: 28)
                .frame(width: 200, height: 44)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
            if let song = model.song {
                HStack(spacing: 8) {
                    Text(song.title).font(wheelFont(22, .semibold)).lineLimit(1)
                    if let v = song.version {
                        Text(v).font(wheelFont(12, .semibold)).foregroundStyle(p.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(p.accent.opacity(0.7), lineWidth: 1))
                    }
                }
                Text(creditLine(song)).font(wheelFont(14)).foregroundStyle(p.dim).lineLimit(1)
            }
        }
        .padding(.horizontal, 24)
    }

    private func creditLine(_ song: SkinSong) -> String {
        guard let bpm = song.bpm, bpm > 0 else { return song.credit }
        return "\(song.credit), \(Int(bpm.rounded())) BPM"
    }

    /// Up to four facts in two columns, from what the song really has.
    private func facts(_ p: WheelPalette, _ song: SkinSong, short: Bool) -> some View {
        var items: [(String, String)] = []
        if let q = song.quality { items.append(("Quality", q)) }
        items.append(("Length", SkinText.clock(song.duration)))
        if let y = song.year { items.append(("Year", String(y))) }
        if let v = song.version { items.append(("Version", v)) }
        if items.count < 4, !song.album.isEmpty { items.append(("Album", song.album)) }
        let shown = Array(items.prefix(4))
        return LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                         alignment: .leading, spacing: short ? 4 : 6) {
            ForEach(shown.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 0) {
                    Text(shown[i].0).font(wheelFont(12)).foregroundStyle(p.dim)
                    Text(shown[i].1).font(wheelFont(14)).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, short ? 8 : 12)
        .wheelGlass(p, corner: 20)
        .padding(.horizontal, 24)
        .padding(.top, short ? 8 : 12)
    }

    private func transport(_ p: WheelPalette, short: Bool) -> some View {
        HStack(spacing: 16) {
            SkinLikeButton(model: model, tint: model.isLiked ? p.accent : p.ink)
            Button(action: model.actions.previous) {
                Image(systemName: "backward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Previous").accessibilityIdentifier("previousButton")
            Button(action: model.actions.playPause) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .stillMaterial(in: Circle())
                    .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.28), p.accent.opacity(0.08)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .overlay(Circle().strokeBorder(p.accent.opacity(0.7), lineWidth: 1.5))
                    .shadow(color: saverLook ? .clear : p.accent.opacity(0.3), radius: 14)
            }
            .accessibilityLabel(model.isPlaying ? "Pause" : "Play").accessibilityIdentifier("playPauseButton")
            Button(action: model.actions.next) {
                Image(systemName: "forward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
            SkinAirPlay(accent: p.accent)
        }
        .buttonStyle(.plain)
        .padding(.top, short ? 6 : 12)
    }
}

/// The round cover. Turns slowly while playing (one turn in 40 s); still with Reduce Motion, when
/// paused, and in thumbnails.
struct WheelSpinCover: View {
    let era: SkinEraArt
    let playing: Bool
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still

    var body: some View {
        let cover = SkinArtView(era: era, slot: .cover, contentMode: .fill, round: true)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 18, y: 12)
        if thumbnail || reduceMotion || still {
            // Still (Saver, Low Power Mode, Reduce Motion) or a thumbnail: the cover does not turn.
            cover
        } else {
            // Paused or the app not active: the clock stops, so the cover rests where it was.
            let running = StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: playing,
                                               sceneActive: scenePhase == .active, thumbnail: thumbnail)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !running)) { ctx in
                let turn = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 40) / 40
                cover.rotationEffect(.degrees(turn * 360))
            }
            .fxMarker(.motion, active: running)
        }
    }
}
