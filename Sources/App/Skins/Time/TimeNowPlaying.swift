import SwiftUI

// Time: Now Playing. A year rail down the left edge with the song as a lit dot on its date, the date as a chip,
// then the era logo, title, credit, a couple of dated facts, the song-shape bar, the buttons and the next song.
// The tracker is read once when the song changes. Nothing the tracker lacks is shown or guessed.
struct TimeNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var info = TimeInfo()

    var body: some View {
        let accent = TimeStyle.accent(model.era.tint)
        let ground = saverLook ? Color.black : TimeStyle.ground(model.era.tint)
        ZStack(alignment: .topLeading) {
            backdrop(ground)
            TimeRail(marks: info.marks, lit: info.date, accent: accent, ground: ground)
                .frame(width: 36)
                .padding(.leading, 8).padding(.top, 76).padding(.bottom, 28)
            VStack(alignment: .leading, spacing: 0) {
                GlassCircleButton(systemImage: "chevron.down", size: 44, label: "Close", id: "skinClose",
                                  action: model.actions.close)
                    .padding(.leading, -8)
                Spacer(minLength: 8)
                if let date = info.date {
                    TimeChip(text: date.text, accent: accent, ground: ground)
                        .padding(.bottom, 8)
                }
                SkinArtView(era: model.era, slot: .logo, skin: TimeStyle.look, titleSize: 40)
                    .frame(maxWidth: 300, maxHeight: 72, alignment: .leading)
                    .accessibilityLabel(model.era.albumTitle)
                titles.padding(.top, 10)
                ForEach(Array(info.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(TimeStyle.text(13)).foregroundStyle(TimeStyle.ink.opacity(0.85))
                        .lineLimit(2).padding(.top, 4)
                }
                controls(accent: accent, ground: ground).padding(.top, 12)
                nextCard(accent: accent, ground: ground).padding(.top, 10)
            }
            .padding(.leading, TimeStyle.railGutter).padding(.trailing, 16).padding(.top, 4).padding(.bottom, 8)
        }
        .foregroundStyle(TimeStyle.ink)
        .background { ground.ignoresSafeArea() }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
        .task(id: "\(model.song?.id ?? "")|\(model.era.art == nil)") {
            guard !thumbnail else { return }
            info = TimeInfo.make(song: model.song, facts: model.tracker())
            await model.prepareTracker()          // the saved tracker copies may still be on disk only
            guard !Task.isCancelled else { return }
            info = TimeInfo.make(song: model.song, facts: model.tracker())
        }
    }

    /// The era's scene fading into the dark ground (plain black on the Saver look).
    @ViewBuilder private func backdrop(_ ground: Color) -> some View {
        if saverLook {
            Color.black.ignoresSafeArea()
        } else {
            GeometryReader { geo in
                SkinArtView(era: model.era, slot: .scene, contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height * 0.7)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    private var titles: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.song.map(TimeText.title) ?? "Nothing playing")
                    .font(TimeStyle.text(26, .semibold)).tracking(-0.4)
                    .lineLimit(2).minimumScaleFactor(0.7)
                Text(model.song?.credit ?? "Pick a song from Home")
                    .font(TimeStyle.text(13)).foregroundStyle(TimeStyle.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            SkinLikeButton(model: model, tint: TimeStyle.accent(model.era.tint))
        }
    }

    /// Song-shape bar with the times, and the transport, on one solid panel (no glass, so it is still on Saver).
    private func controls(accent: Color, ground: Color) -> some View {
        VStack(spacing: 4) {
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                VStack(spacing: 2) {
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? min(1, t / model.duration) : 0,
                                 accent: accent, onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 36)
                    HStack {
                        Text(SkinText.clock(t))
                        Spacer()
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    }
                    .font(TimeStyle.text(12, .medium).monospacedDigit()).foregroundStyle(TimeStyle.dim)
                }
            }
            SkinTransport(model: model, tint: .white, playSize: 60)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(ground.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(TimeStyle.hair, lineWidth: 1))
    }

    /// The "Next" card: the next song in the queue; tap opens the queue.
    @ViewBuilder private func nextCard(accent: Color, ground: Color) -> some View {
        if let next = model.next {
            Button(action: model.actions.openQueue) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Next").foregroundStyle(TimeStyle.dim)
                        Spacer()
                        Text(SkinText.clock(next.duration)).monospacedDigit().foregroundStyle(TimeStyle.dim)
                    }
                    .font(TimeStyle.text(12))
                    Text(TimeText.title(next)).font(TimeStyle.text(16, .semibold)).lineLimit(1)
                    Text(next.credit).font(TimeStyle.text(12)).foregroundStyle(TimeStyle.dim).lineLimit(1)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ground.opacity(0.85)))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(TimeStyle.hair, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("skinNextPeek")
        }
    }
}
