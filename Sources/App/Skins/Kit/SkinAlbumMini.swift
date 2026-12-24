import SwiftUI

/// What one look gives the album page's mini player: its typeface, colours and corner shapes.
struct SkinMiniStyle {
    let font: (CGFloat, Font.Weight) -> Font
    let accent: Color
    let ink: Color
    /// The solid colour of the bar and the strip behind it.
    let fill: Color
    let corner: CGFloat
    let coverCorner: CGFloat

    static func look(_ skin: LookSkin, era: SkinEraArt) -> SkinMiniStyle {
        let tint = era.tint
        switch skin.drawn {
        case .sandwich:
            let p = SandwichPalette(era)
            return .init(font: { .sandwich($0, $1) }, accent: p.accent, ink: .white, fill: p.dark, corner: 20, coverCorner: 8)
        case .chain:
            return .init(font: { ChainStyle.font($0, $1) }, accent: ChainStyle.accent(era), ink: .white,
                         fill: ChainStyle.ground, corner: 8, coverCorner: 8)
        case .jewelCase:
            return .init(font: { CaseStyle.font($0, $1) }, accent: CaseStyle.accent(tint), ink: CaseStyle.ink,
                         fill: CaseStyle.dark(tint, level: 0.12), corner: 28, coverCorner: 10)
        case .wheel:
            let p = WheelPalette(era)
            return .init(font: { wheelFont($0, $1) }, accent: p.accent, ink: p.ink, fill: p.night, corner: 24, coverCorner: 18)
        case .titleCard:
            return .init(font: { TitleCardStyle.text($0, $1) }, accent: TitleCardStyle.accent(tint), ink: TitleCardStyle.ink,
                         fill: TitleCardStyle.ground, corner: 28, coverCorner: 20)
        case .lineup:
            return .init(font: { LineupStyle.font($0, $1) }, accent: LineupStyle.accent(tint), ink: LineupStyle.ink,
                         fill: LineupStyle.dark(tint, level: 0.1), corner: 32, coverCorner: 6)
        case .halo:
            return .init(font: { HaloStyle.font($0, $1) }, accent: HaloStyle.accent(tint), ink: .white,
                         fill: HaloStyle.dark(tint), corner: HaloToken.miniHeight / 2, coverCorner: 20)
        case .contactSheet:
            return .init(font: { ContactStyle.font($0, $1) }, accent: ContactStyle.accent(tint), ink: ContactStyle.ink,
                         fill: ContactStyle.dark(tint), corner: 8, coverCorner: 6)
        case .pocket:
            let p = PocketPalette(era)
            return .init(font: { pocketFont($0, $1) }, accent: p.accent, ink: p.ink, fill: p.night, corner: 26, coverCorner: 18)
        case .stencil:
            return .init(font: { StencilStyle.text($0, $1) }, accent: StencilStyle.accent(tint), ink: StencilStyle.ink,
                         fill: StencilStyle.ground, corner: 30, coverCorner: 6)
        case .time:
            return .init(font: { TimeStyle.text($0, $1) }, accent: TimeStyle.accent(tint), ink: TimeStyle.ink,
                         fill: TimeStyle.ground(tint), corner: 16, coverCorner: 8)
        case .roster:
            return .init(font: { RosterStyle.text($0, $1) }, accent: RosterStyle.accent(tint), ink: .white,
                         fill: RosterStyle.dark(tint), corner: 8, coverCorner: 4)
        default:
            return .init(font: { XrayStyle.text($0, $1) }, accent: XrayStyle.accent(tint), ink: XrayStyle.ink,
                         fill: XrayStyle.ground, corner: 14, coverCorner: 8)
        }
    }
}

/// The slim mini player of a skin album page: cover, title, artist, play/pause, next.
/// Tapping it opens Now Playing the same way the app's own mini player does. Empty with no song.
struct SkinAlbumMini: View {
    let style: SkinMiniStyle

    @EnvironmentObject private var player: PlayerModel
    @Environment(\.saverLook) private var saverLook
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        if let track = player.currentTrack, !thumbnail {
            HStack(spacing: 4) {
                Button { AppServices.router.openNowPlaying = true } label: {
                    HStack(spacing: 12) {
                        CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: style.coverCorner)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(track.title).font(style.font(14, .semibold)).lineLimit(1)
                            Text(track.shownArtist).font(style.font(12, .regular))
                                .foregroundStyle(style.ink.opacity(0.75)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerOpen")

                button(player.isPlaying ? "pause.fill" : "play.fill", label: player.isPlaying ? "Pause" : "Play",
                       id: "skinAlbumPlayPause") { player.togglePlayPause() }
                button("forward.fill", label: "Next song", id: "skinAlbumNext") { player.next() }
                    .disabled(!player.queue.canGoNext)
                    .opacity(player.queue.canGoNext ? 1 : 0.4)
            }
            .foregroundStyle(style.ink)
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: style.corner, style: .continuous)
                ZStack {
                    shape.fill(saverLook ? .black : style.fill)
                    if !saverLook { shape.fill(.white.opacity(0.08)) }
                    shape.strokeBorder(style.accent.opacity(0.35), lineWidth: 1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
        }
    }

    private func button(_ icon: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(style.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The mini player pinned to the bottom of an album page, on a solid strip so the song list never
/// shows through. Pocket does not use this: it puts the mini player above its wheel.
struct SkinAlbumBar: View {
    let skin: LookSkin
    let era: SkinEraArt

    @EnvironmentObject private var player: PlayerModel
    @Environment(\.saverLook) private var saverLook
    @Environment(\.skinThumbnail) private var thumbnail

    /// Halo: the strip fades in from where the edge light's parts end and is solid where the text starts.
    private var haloSides: some View {
        let clear = HaloToken.edgeInset + HaloToken.partLength
        let fade = HaloToken.margin - clear
        return HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: fade)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: fade)
        }
        .padding(.horizontal, clear)
    }

    var body: some View {
        if player.currentTrack != nil && !thumbnail {
            let style = SkinMiniStyle.look(skin, era: era)
            let ground = saverLook ? Color.black : style.fill
            if skin.drawn == .halo {
                // kept inside the edge light
                SkinAlbumMini(style: style)
                    .padding(.horizontal, HaloToken.margin)
                    .padding(.vertical, 8)
                    .background { ground.mask { haloSides } }
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom)
                            .frame(height: 16)
                            .mask { haloSides }
                            .offset(y: -16)
                            .allowsHitTesting(false)
                    }
            } else {
                SkinAlbumMini(style: style)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .background { ground.ignoresSafeArea(edges: .bottom) }
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom)
                            .frame(height: 16)
                            .offset(y: -16)
                            .allowsHitTesting(false)
                    }
            }
        }
    }
}
