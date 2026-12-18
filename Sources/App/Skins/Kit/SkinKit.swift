import SwiftUI

// Looks as themes: the shared kit, so 13 looks do not each reinvent the same parts.
// The contract is the type names, inits and behaviour written here; the bodies are first versions
// that work, polished by the kit builder (TODO(kit)). Skins use only these inits.
//
// Rules that must always hold:
// - SkinArtView never shows an empty or broken view: every slot falls back (SkinArtFallback), and an
//   asset that fails to load shows its fallback. Art keeps its aspect ratio (never stretched).
// - Touch targets are at least 44 x 44 pt.
// - SkinTransport keeps the identifiers previousButton, playPauseButton, nextButton.
// - skinSwapHold gives the identifier nowPlayingBackground and opens the swap screen after a 0.5 s hold.

// MARK: fonts

extension Font {
    /// The look's own font (LookSkin.fontFamily) at `size`, scaled with Dynamic Type relative to `style`.
    /// Falls back to the system font when the look has none or the font file is missing.
    static func skin(_ skin: LookSkin, size: CGFloat, weight: Font.Weight = .regular,
                     relativeTo style: Font.TextStyle = .body) -> Font {
        // TODO(kit): bundled fonts (Schibsted Grotesk, Geist, Archivo, Bricolage Grotesque) + weights.
        guard let family = skin.fontFamily else { return .system(size: size, weight: weight) }
        return .custom(family, size: size, relativeTo: style).weight(weight)
    }
}

// MARK: art

/// Draws one art slot of an era, with the fallbacks. `contentMode` .fit keeps the whole picture
/// (logos, figures, pendants), .fill covers the frame (scenes, covers). `round` crops to a circle.
struct SkinArtView: View {
    let era: SkinEraArt
    let slot: SkinArtSlot
    var contentMode: ContentMode = .fit
    var round: Bool = false
    /// The look, for the .titleText fallback's font.
    var skin: LookSkin = .classic
    var titleSize: CGFloat = 34

    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        let source = era.source(slot)
        Group {
            switch source {
            case .stillCover:
                SkinStillCover(era: era, contentMode: contentMode)
            case .blurredCover:
                SkinBlurredCover(era: era)
            case .titleText:
                Text(era.albumTitle)
                    .font(.skin(skin, size: titleSize, weight: .bold, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                    .lineLimit(2)
            case .logo:
                if let logo = era.art?.logo {
                    ArtLogoView(logo: logo, title: era.albumTitle)
                } else {
                    Text(era.albumTitle).foregroundStyle(.white)
                }
            default:
                if let asset = era.asset(for: source) {
                    ArtAssetView(asset: asset, source: ArtStore.shared, contentMode: contentMode) {
                        SkinStillCover(era: era, contentMode: contentMode)
                    }
                } else {
                    SkinStillCover(era: era, contentMode: contentMode)
                }
            }
        }
        .modifier(SkinRoundCrop(round: round))
    }
}

private struct SkinRoundCrop: ViewModifier {
    let round: Bool
    func body(content: Content) -> some View {
        if round { content.clipShape(Circle()) } else { content }
    }
}

/// The library's still cover, aspect kept.
struct SkinStillCover: View {
    let era: SkinEraArt
    var contentMode: ContentMode = .fill
    var body: some View {
        CoverView(thumb: era.thumb, title: era.albumTitle, pixels: 600, corner: 0)
            .aspectRatio(1, contentMode: contentMode)
    }
}

/// The cover enlarged, blurred and darkened: the background when an era has no scene.
struct SkinBlurredCover: View {
    let era: SkinEraArt
    var darken: Double = 0.45
    var body: some View {
        GeometryReader { geo in
            CoverView(thumb: era.thumb, title: era.albumTitle, pixels: 300, corner: 0)
                .aspectRatio(1, contentMode: .fill)
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(1.3)
                .blur(radius: 40)
                .overlay(Color.black.opacity(darken))
                .clipped()
        }
    }
}

// MARK: glass

/// A clear-glass circle button (the play button on most looks). At least 44 pt.
struct GlassCircleButton: View {
    let systemImage: String
    var size: CGFloat = 64
    var tint: Color = .white
    let label: String
    var id: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: max(44, size), height: max(44, size))
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .modifier(SkinOptionalID(id: id))
    }
}

/// A capsule button: filled with `tint` (Play) or clear glass (Shuffle). At least 44 pt tall.
struct GlassCapsuleButton: View {
    let title: String
    var systemImage: String? = nil
    var filled: Bool = false
    var tint: Color = .white
    var font: Font = .headline
    var id: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(font)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background {
                if filled { Capsule().fill(tint.opacity(0.85)) } else { Capsule().fill(.ultraThinMaterial) }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(filled ? 0.45 : 0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .modifier(SkinOptionalID(id: id))
    }
}

/// A rounded clear-glass panel.
struct GlassPanel<Content: View>: View {
    var corner: CGFloat = 26
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
    }
}

struct SkinOptionalID: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}

// MARK: song shape

enum SkinShapeStyle {
    case bars     // vertical bars along a line (Sandwich, Case)
    case mirror   // bars mirrored up and down from a centre line (Chain)
    case ring     // bars standing out from a circle (Wheel, drawn around the cover)
}

/// The song-shape bar: played part in `accent`, the rest dim. Drag (or, for .ring, drag around the
/// circle) to seek; `onSeek` gets the fraction 0...1. With `levels` nil it draws an even low line.
struct SkinShapeBar: View {
    let levels: [Double]?
    /// Fraction played, 0...1.
    let progress: Double
    var style: SkinShapeStyle = .bars
    var accent: Color = .white
    var barCount: Int = 64
    var onSeek: (Double) -> Void = { _ in }

    var body: some View {
        // TODO(kit): mirror and ring styles, scrubbing feedback, haptic on release.
        let bars = SongShape.bars(energy: levels ?? Array(repeating: 0.2, count: barCount), count: barCount)
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2) {
                ForEach(bars.indices, id: \.self) { i in
                    Capsule()
                        .fill(Double(i) / Double(max(1, bars.count)) < progress ? accent : accent.opacity(0.3))
                        .frame(height: max(2, geo.size.height * bars[i]))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                onSeek(min(1, max(0, v.location.x / max(1, geo.size.width))))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Song position")
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}

/// Re-reads the elapsed time twice a second (it is not published) and hands it to `content`.
struct SkinProgressReader<Content: View>: View {
    let elapsed: () -> Double
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        if thumbnail {
            content(elapsed())
        } else {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in content(elapsed()) }
        }
    }
}

// MARK: controls

/// Previous, play/pause, next. The play button is a clear glass circle. Keeps the UI-test identifiers.
struct SkinTransport: View {
    let model: NowPlayingScreenModel
    var tint: Color = .white
    var playSize: CGFloat = 72

    var body: some View {
        HStack(spacing: 44) {
            Button(action: model.actions.previous) {
                Image(systemName: "backward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Previous").accessibilityIdentifier("previousButton")
            GlassCircleButton(systemImage: model.isPlaying ? "pause.fill" : "play.fill", size: playSize, tint: tint,
                              label: model.isPlaying ? "Pause" : "Play", id: "playPauseButton",
                              action: model.actions.playPause)
            Button(action: model.actions.next) {
                Image(systemName: "forward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
    }
}

/// The heart. Filled when liked.
struct SkinLikeButton: View {
    let model: NowPlayingScreenModel
    var tint: Color = .white
    var body: some View {
        Button(action: model.actions.toggleLike) {
            Image(systemName: model.isLiked ? "heart.fill" : "heart")
                .font(.system(size: 22)).foregroundStyle(tint).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isLiked ? "Unlike" : "Like")
        .accessibilityIdentifier("skinLikeButton")
    }
}

/// The small next-song peek on the bottom edge ("Next  Power Trip  4:24"). Tap opens the queue.
struct SkinNextPeek: View {
    let next: SkinSong?
    var font: Font = .subheadline
    let action: () -> Void

    var body: some View {
        if let next {
            Button(action: action) {
                HStack(spacing: 10) {
                    Text("Next").foregroundStyle(.white.opacity(0.55))
                    Text(next.title).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(SkinText.clock(next.duration)).foregroundStyle(.white.opacity(0.55)).monospacedDigit()
                }
                .font(font)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("skinNextPeek")
        }
    }
}

/// One song row on an album page: number (or a playing mark), title + credit, length.
struct SkinTrackRow: View {
    let song: SkinSong
    let index: Int
    var isPlaying: Bool = false
    var accent: Color = .white
    var titleFont: Font = .body
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if isPlaying { Image(systemName: "play.fill").foregroundStyle(accent) }
                    else { Text("\(song.number ?? index + 1)").foregroundStyle(.white.opacity(0.5)) }
                }
                .font(.footnote.monospacedDigit())
                .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                        .font(titleFont).foregroundStyle(isPlaying ? accent : .white).lineLimit(1)
                    Text(song.credit).font(.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(SkinText.clock(song.duration)).font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}

// MARK: swap hold

extension View {
    /// Put on a look's Now Playing background: holding it 0.5 s opens the quick-swap screen.
    /// Gives the identifier nowPlayingBackground. Does nothing in a thumbnail.
    func skinSwapHold(_ open: @escaping () -> Void) -> some View {
        modifier(SkinSwapHold(open: open))
    }
}

private struct SkinSwapHold: ViewModifier {
    let open: () -> Void
    @Environment(\.skinThumbnail) private var thumbnail

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.5) { if !thumbnail { open() } }
            .accessibilityIdentifier("nowPlayingBackground")
            .accessibilityAction(named: "Change look") { if !thumbnail { open() } }
    }
}
