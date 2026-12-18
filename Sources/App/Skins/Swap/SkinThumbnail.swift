import SwiftUI

// Looks as themes: a small picture of a look's Now Playing, used by the swap screen and the Looks page.
// The real screen is drawn at a phone's design size (390 x 844) and scaled down, so it always matches
// the look. Classic gets a small static drawing (not today's NowPlayingView); unbuilt looks get a dim card.
//
// Rules that must always hold:
// - A thumbnail takes no touches and is hidden from VoiceOver (the button around it carries the label).
// - Nothing in a thumbnail plays video (the skinThumbnail environment value is true).
struct SkinThumbnail: View {
    let skin: LookSkin
    let model: NowPlayingScreenModel
    let width: CGFloat

    private static let designWidth: CGFloat = 390
    private static let designHeight: CGFloat = 844

    var body: some View {
        let scale = width / Self.designWidth
        let height = Self.designHeight * scale
        let corner = 52 * scale
        content
            .frame(width: Self.designWidth, height: Self.designHeight)
            .environment(\.skinThumbnail, true)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: max(1, 3 * scale))
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if !skin.isBuilt {
            SoonCard(skin: skin)
        } else if skin == .classic {
            ClassicThumbnailArt(model: model)
        } else {
            SkinNowPlayingHost(skin: skin, model: model)
        }
    }
}

/// A small static drawing of today's Now Playing: cover, title, a line, three transport glyphs.
private struct ClassicThumbnailArt: View {
    let model: NowPlayingScreenModel

    var body: some View {
        ZStack {
            SkinBlurredCover(era: model.era)
            VStack(spacing: 18) {
                Spacer(minLength: 90)
                SkinArtView(era: model.era, slot: .cover, contentMode: .fill)
                    .frame(width: 310, height: 310)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text(model.song?.title ?? model.era.albumTitle)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(model.song?.artist ?? model.era.artist)
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                Capsule().fill(.white.opacity(0.35)).frame(height: 6).padding(.horizontal, 40)
                HStack(spacing: 56) {
                    Image(systemName: "backward.fill")
                    Image(systemName: "pause.fill").font(.system(size: 52))
                    Image(systemName: "forward.fill")
                }
                .font(.system(size: 36))
                .foregroundStyle(.white)
                Spacer(minLength: 90)
            }
            .padding(.horizontal, 24)
        }
    }
}

/// For a look that is not built yet: its number and name, and "Soon".
private struct SoonCard: View {
    let skin: LookSkin

    var body: some View {
        ZStack {
            Color(red: 0.10, green: 0.12, blue: 0.13)
            VStack(spacing: 14) {
                Text("\(skin.number)")
                    .font(.system(size: 120, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.35))
                Text(skin.title)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("Soon")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 20)
        }
    }
}
