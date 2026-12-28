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

    /// Where art files come from: in a thumbnail never a video (posters and stills only).
    private var artSource: ArtFileSource {
        if thumbnail { return SkinStillsOnlySource.shared }
        return ArtStore.shared
    }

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
                    SkinLogoFit(logo: logo, title: era.albumTitle, source: artSource,
                                skin: skin, titleSize: titleSize)
                        .modifier(SkinLogoEdge(asset: logo.still ?? logo.motion))
                } else {
                    Text(era.albumTitle).foregroundStyle(.white)
                }
            default:
                if let asset = era.asset(for: source) {
                    ArtAssetView(asset: asset, source: artSource, contentMode: contentMode) {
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

/// The art store with video switched off: handed to the art views inside a thumbnail, so they show
/// the poster or still and never start a video. Everything else is passed straight through.
@MainActor
final class SkinStillsOnlySource: ArtFileSource {
    static let shared = SkinStillsOnlySource()
    private let store: ArtFileSource = ArtStore.shared

    func album(album: String, artist: String) -> ArtAlbum? { store.album(album: album, artist: artist) }
    func cachedFile(sha256: String, type: ArtAsset.Kind) -> URL? { store.cachedFile(sha256: sha256, type: type) }
    func file(sha256: String, type: ArtAsset.Kind) async -> URL? { await store.file(sha256: sha256, type: type) }
    var videoAllowed: Bool { false }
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
    @Environment(\.stillLook) private var still
    var body: some View {
        if StillRule.mayBlur(still: still) {
            blurred
        } else {
            // Still (Saver or Low Power Mode): the plain ground colour, no blur.
            Velvet.Color.groundTop
        }
    }

    private var blurred: some View {
        GeometryReader { geo in
            CoverView(thumb: era.thumb, title: era.albumTitle, pixels: 300, corner: 0)
                .aspectRatio(1, contentMode: .fill)
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(1.3)
                .blur(radius: 40)
                .overlay(Color.black.opacity(darken))
                .clipped()
        }
        .fxMarker(.blur)
    }
}

// MARK: glass

// Clear glass, as in the mockups (docs/design/round3/shared/base.css, .glass): a very light fill that
// is a little brighter at the top-left, a thin bright rim (strongest on top, faint underneath), a soft
// inner highlight just inside the top edge, and a soft shadow. Always sits over real art.
private struct SkinGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var strength: Double = 1
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        if still {
            // Saver or Low Power Mode: a solid fill and a thin rim, no material, no inner blur, no shadow.
            content
                .background { shape.fill(tint ?? Velvet.Color.bar) }
                .overlay { shape.strokeBorder(Velvet.Color.rule, lineWidth: 1).allowsHitTesting(false) }
        } else {
            glass(content)
        }
    }

    private func glass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial).opacity(0.55).fxMarker(.blur)
                    shape.fill(LinearGradient(
                        colors: [.white.opacity(0.17 * strength), .white.opacity(0.05 * strength), .white.opacity(0.10 * strength)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    if let tint { shape.fill(tint.opacity(0.85)) }
                }
            }
            .overlay {
                // Soft inner highlight just inside the top edge.
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear],
                                                  startPoint: .top, endPoint: .center), lineWidth: 3)
                    .blur(radius: 1.5)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            .overlay {
                // The thin bright rim.
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.16), .white.opacity(0.30)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}

/// A material (frosted) background that becomes a solid fill when the screen is still (Saver or Low Power Mode).
private struct StillMaterialBackground<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        if still {
            content.background(Velvet.Color.bar, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape).fxMarker(.blur)
        }
    }
}

extension View {
    /// `.background(.ultraThinMaterial, in: shape)`, but a solid fill when still.
    func stillMaterial<S: Shape>(in shape: S) -> some View {
        modifier(StillMaterialBackground(shape: shape))
    }
}

/// Shrinks to 96% in 120 ms while pressed (no animation with Reduce Motion).
private struct SkinGlassPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A clear-glass circle button (the play button on most looks). At least 44 pt.
struct GlassCircleButton: View {
    let systemImage: String
    var size: CGFloat = 64
    var tint: Color = .white
    let label: String
    var id: String? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: max(44, size), height: max(44, size))
                .modifier(SkinGlassSurface(shape: Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(SkinGlassPressStyle())
        .opacity(isEnabled ? 1 : 0.4)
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
    /// The label's colour; dark on a button filled with a full-strength accent.
    var ink: Color = .white
    var font: Font = .headline
    var id: String? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(font)
            .foregroundStyle(ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .modifier(SkinGlassSurface(shape: Capsule(), tint: filled ? tint : nil, strength: filled ? 0.6 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(SkinGlassPressStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .modifier(SkinOptionalID(id: id))
    }
}

/// A rounded clear-glass panel.
struct GlassPanel<Content: View>: View {
    var corner: CGFloat = 26
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .modifier(SkinGlassSurface(shape: RoundedRectangle(cornerRadius: corner, style: .continuous)))
    }
}

struct SkinOptionalID: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}

/// Re-reads the elapsed time twice a second (once a second when still; it is not published) and hands it
/// to `content`. It stands still (shows the value as it is) while the music is paused, the app is not active
/// or in a thumbnail.
struct SkinProgressReader<Content: View>: View {
    let elapsed: () -> Double
    var playing: Bool = true
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still

    var body: some View {
        if thumbnail {
            content(elapsed())
        } else {
            let running = playing && scenePhase == .active
            TimelineView(.animation(minimumInterval: StillRule.progressInterval(still: still), paused: !running)) { _ in
                content(elapsed())
            }
            // Ticking the progress text once a second is allowed when still, so only count the faster ticking.
            .fxMarker(.motion, active: running && !still)
        }
    }
}

// MARK: narrow phones

/// iPhone SE and mini widths. The 390 pt design width and wider are left as they are.
enum SkinNarrow {
    static func isNarrow(_ width: CGFloat) -> Bool { width > 0 && width < 390 }
}

// MARK: controls

/// Previous, play/pause, next. The play button is a clear glass circle. Keeps the UI-test identifiers.
struct SkinTransport: View {
    let model: NowPlayingScreenModel
    var tint: Color = .white
    var playSize: CGFloat = 72
    /// Set on narrow phones: the heart and AirPlay join this row, all five spread evenly.
    var spreadAccent: Color? = nil

    var body: some View {
        Group {
            if let accent = spreadAccent {
                HStack(spacing: 0) {
                    SkinLikeButton(model: model, tint: accent)
                    Spacer(minLength: 0)
                    previousButton
                    Spacer(minLength: 0)
                    playButton
                    Spacer(minLength: 0)
                    nextButton
                    Spacer(minLength: 0)
                    SkinAirPlay(accent: accent)
                }
            } else {
                HStack(spacing: 44) {
                    previousButton
                    playButton
                    nextButton
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
    }

    private var previousButton: some View {
        Button(action: model.actions.previous) {
            Image(systemName: "backward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
        }
        .accessibilityLabel("Previous").accessibilityIdentifier("previousButton")
    }

    private var playButton: some View {
        GlassCircleButton(systemImage: model.isPlaying ? "pause.fill" : "play.fill", size: playSize, tint: tint,
                          label: model.isPlaying ? "Pause" : "Play", id: "playPauseButton",
                          action: model.actions.playPause)
    }

    private var nextButton: some View {
        Button(action: model.actions.next) {
            Image(systemName: "forward.end.fill").font(.system(size: 26)).frame(width: 52, height: 52)
        }
        .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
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
            .accessibilityElement(children: .contain)  // without this the id below replaces every child's own id
            .accessibilityIdentifier("nowPlayingBackground")
            .accessibilityAction(named: "Change look") { if !thumbnail { open() } }
    }
}
