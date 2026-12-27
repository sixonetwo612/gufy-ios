import SwiftUI

// Pocket: Now Playing. The cover stands on a glossy floor over the blurred wash, the name logo over its
// reflection, the title, and one clear-glass wheel at the bottom. The wheel's marks are the controls:
// Menu closes, previous, next and play/pause; the song-shape bar runs round the hub; turning the wheel
// seeks (5 s a step). Times sit in the corners beside the wheel's top, the next song and the heart
// beside its bottom.
struct PocketNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        let p = PocketPalette(model.era)
        GeometryReader { geo in
            let s = geo.size.width / 393
            let d = min(300 * s, geo.size.width * 0.78)
            // The cover shrinks on short phones so the wheel and the title still fit.
            let side = max(150, min(268 * s, geo.size.height - 44 - d - 190))
            ZStack {
                PocketWash(era: model.era, palette: p)
                VStack(spacing: 0) {
                    topBar(p)
                    cover(side: side)
                    titleBlock(p, side: side)
                    Spacer(minLength: 8)
                    SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                        wheelBlock(p, d: d, t: t, width: geo.size.width)
                    }
                    .padding(.bottom, 8)
                }
                .foregroundStyle(p.ink)
            }
        }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    private func topBar(_ p: PocketPalette) -> some View {
        HStack {
            Text(model.era.albumTitle).font(pocketFont(13, .medium)).foregroundStyle(p.dim).lineLimit(1)
                .padding(.leading, 20)
            Spacer()
            Button(action: model.actions.openMore) {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More").accessibilityIdentifier("skinMoreButton")
            .padding(.trailing, 8)
        }
        .frame(height: 44)
    }

    private func cover(side: CGFloat) -> some View {
        PocketCoverTile(era: model.era, side: side)
            .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
            .accessibilityHidden(true)
    }

    private func titleBlock(_ p: PocketPalette, side: CGFloat) -> some View {
        VStack(spacing: 4) {
            // The logo sits over the reflection.
            SkinArtView(era: model.era, slot: .logo, skin: PocketSkin.skin, titleSize: 26)
                .frame(width: 150, height: 40)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                .padding(.top, -side * 0.2 + 4)
            if let song = model.song {
                HStack(spacing: 8) {
                    Text(song.title).font(pocketFont(24, .bold)).lineLimit(1).tracking(-0.3)
                    if let v = song.version {
                        Text(v).font(pocketFont(12, .semibold)).foregroundStyle(p.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(p.accent.opacity(0.7), lineWidth: 1))
                    }
                }
                Text(song.credit).font(pocketFont(14)).foregroundStyle(p.dim).lineLimit(1)
                // "3 of 22 · Lossless": only the parts we know; no line when both are missing.
                let extras = [model.queuePosition, model.qualityBadge].compactMap { $0 }
                if !extras.isEmpty {
                    Text(extras.joined(separator: " · ")).font(pocketFont(12, .medium)).foregroundStyle(p.dim)
                        .lineLimit(1).accessibilityIdentifier("pocketQueueLine")
                }
            }
        }
        .padding(.horizontal, 24)
    }

    // MARK: the wheel and what sits beside it

    private func wheelBlock(_ p: PocketPalette, d: CGFloat, t: Double, width: CGFloat) -> some View {
        let progress = model.duration > 0 ? min(1, max(0, t / model.duration)) : 0
        return ZStack {
            PocketWheel(
                palette: p, size: d,
                // one tick per song in the queue; none for a single song
                ticks: model.queuePosition == nil ? 0 : model.queueCount, lit: model.queueIndex, tickArc: 165,
                menu: PocketMark(label: "Close", id: "skinCloseButton", action: model.actions.close),
                previous: PocketMark(label: "Previous", id: "previousButton", action: model.actions.previous),
                next: PocketMark(label: "Next", id: "nextButton", action: model.actions.next),
                playPause: (PocketMark(label: model.isPlaying ? "Pause" : "Play", id: "playPauseButton",
                                       action: model.actions.playPause), model.isPlaying),
                hubAction: PocketMark(label: model.isPlaying ? "Pause" : "Play", id: "pocketHub",
                                      action: model.actions.playPause),
                onSpin: { steps in
                    let to = model.elapsed() + Double(steps) * 5
                    model.actions.seek(min(model.duration, max(0, to)))
                },
                inner: {
                    SkinShapeBar(levels: model.levels, progress: progress, style: .ring, accent: p.accent,
                                 barCount: 72, onSeek: { model.actions.seek($0 * model.duration) })
                },
                hub: { PocketHubArt(era: model.era) })
            // Corners beside the wheel.
            VStack {
                HStack {
                    Text(SkinText.clock(t))
                    Spacer()
                    Text(SkinText.remaining(elapsed: t, duration: model.duration)).foregroundStyle(p.dim)
                }
                .font(pocketFont(12, .medium).monospacedDigit())
                .padding(.horizontal, 20).padding(.top, 6)
                Spacer()
                HStack {
                    nextPeek(p)
                    Spacer()
                    SkinLikeButton(model: model, tint: model.isLiked ? p.accent : p.ink)
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(width: width, height: d)
    }

    @ViewBuilder private func nextPeek(_ p: PocketPalette) -> some View {
        if let next = model.next {
            Button(action: model.actions.openQueue) {
                (Text("Next: ").foregroundStyle(p.dim) + Text(next.title).fontWeight(.bold))
                    .font(pocketFont(13)).lineLimit(1)
                    .frame(maxWidth: 96, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next song: \(next.title)").accessibilityIdentifier("skinNextPeek")
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }
}

/// The hub's picture: the era's pendant, else its cover cropped round.
struct PocketHubArt: View {
    let era: SkinEraArt
    var body: some View {
        if era.source(.pendant) == .pendant {
            SkinArtView(era: era, slot: .pendant, contentMode: .fit)
        } else {
            SkinArtView(era: era, slot: .cover, contentMode: .fill, round: true)
                .clipShape(Circle())
        }
    }
}
