import SwiftUI

// Looks as themes: the skin protocol and the hosts that pick a skin's views.
//
// Rules that must always hold:
// - Classic is never drawn through these hosts: the three entry points (RootView's Now Playing overlay,
//   AlbumView, HomeView) draw today's views untouched when the skin is classic (the classic adapter),
//   and only hand over to a host for a built look. So classic looks and behaves exactly as before.
// - A skin's views only read their model and call its actions (SkinModels.swift).
// - Every skin keeps the accessibility identifiers UI tests use: previousButton, playPauseButton,
//   nextButton (SkinTransport gives them), nowPlayingBackground (skinSwapHold gives it), albumPlay, albumShuffle.
// - In a thumbnail (`skinThumbnail` true) a skin draws posters only (no video), takes no touches and
//   starts no timers beyond SkinProgressReader.
// - The hosts mark their root with "skin.nowplaying.<name>", "skin.album.<name>", "skin.home.<name>".

/// The three screens of one look.
@MainActor
protocol SkinScreens {
    associatedtype NowPlayingScreen: View
    associatedtype AlbumScreen: View
    associatedtype HomeScreen: View

    static var skin: LookSkin { get }

    @ViewBuilder func nowPlaying(_ model: NowPlayingScreenModel) -> NowPlayingScreen
    @ViewBuilder func album(_ model: AlbumScreenModel) -> AlbumScreen
    @ViewBuilder func home(_ model: HomeScreenModel) -> HomeScreen
}

extension EnvironmentValues {
    /// True inside a look thumbnail (swap screen, Looks page): posters only, no touches, no video.
    @Entry var skinThumbnail: Bool = false
}

/// Now Playing for a built look. `skin` should already be `drawn` (LookStore.skin(forEra:)).
struct SkinNowPlayingHost: View {
    let skin: LookSkin
    let model: NowPlayingScreenModel

    var body: some View {
        Group {
            switch skin.drawn {
            case .sandwich: SandwichSkin().nowPlaying(model)
            case .chain: ChainSkin().nowPlaying(model)
            case .jewelCase: CaseSkin().nowPlaying(model)
            case .wheel: WheelSkin().nowPlaying(model)
            case .titleCard: TitleCardSkin().nowPlaying(model)
            case .lineup: LineupSkin().nowPlaying(model)
            case .halo: HaloSkin().nowPlaying(model)
            case .contactSheet: ContactSheetSkin().nowPlaying(model)
            case .pocket: PocketSkin().nowPlaying(model)
            case .stencil: StencilSkin().nowPlaying(model)
            case .time: TimeSkin().nowPlaying(model)
            case .roster: RosterSkin().nowPlaying(model)
            case .xray: XraySkin().nowPlaying(model)
            default: SkinClassicPlaceholder(skin: skin)
            }
        }
        .dynamicTypeSize(...SkinTextScale.limit)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("skin.nowplaying.\(skin.drawn.rawValue)")
    }
}

/// The album page for a built look.
struct SkinAlbumHost: View {
    let skin: LookSkin
    let model: AlbumScreenModel

    var body: some View {
        Group {
            switch skin.drawn {
            case .sandwich: SandwichSkin().album(model)
            case .chain: ChainSkin().album(model)
            case .jewelCase: CaseSkin().album(model)
            case .wheel: WheelSkin().album(model)
            case .titleCard: TitleCardSkin().album(model)
            case .lineup: LineupSkin().album(model)
            case .halo: HaloSkin().album(model)
            case .contactSheet: ContactSheetSkin().album(model)
            case .pocket: PocketSkin().album(model)
            case .stencil: StencilSkin().album(model)
            case .time: TimeSkin().album(model)
            case .roster: RosterSkin().album(model)
            case .xray: XraySkin().album(model)
            default: SkinClassicPlaceholder(skin: skin)
            }
        }
        // the slim mini player (Pocket places its own, above the wheel)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if skin.drawn != .pocket { SkinAlbumBar(skin: skin, era: model.era) }
        }
        .dynamicTypeSize(...SkinTextScale.limit)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("skin.album.\(skin.drawn.rawValue)")
    }
}

/// Home for a built look.
struct SkinHomeHost: View {
    let skin: LookSkin
    let model: HomeScreenModel

    var body: some View {
        Group {
            switch skin.drawn {
            case .sandwich: SandwichSkin().home(model)
            case .chain: ChainSkin().home(model)
            case .jewelCase: CaseSkin().home(model)
            case .wheel: WheelSkin().home(model)
            case .titleCard: TitleCardSkin().home(model)
            case .lineup: LineupSkin().home(model)
            case .halo: HaloSkin().home(model)
            case .contactSheet: ContactSheetSkin().home(model)
            case .pocket: PocketSkin().home(model)
            case .stencil: StencilSkin().home(model)
            case .time: TimeSkin().home(model)
            case .roster: RosterSkin().home(model)
            case .xray: XraySkin().home(model)
            default: SkinClassicPlaceholder(skin: skin)
            }
        }
        .dynamicTypeSize(...SkinTextScale.limit)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("skin.home.\(skin.drawn.rawValue)")
    }
}

/// Only reached if a caller forgets the classic adapter rule; draws a quiet name card, never a blank.
struct SkinClassicPlaceholder: View {
    let skin: LookSkin
    var body: some View {
        ZStack {
            Color.black
            Text(skin.title).foregroundStyle(.white.opacity(0.6))
        }
    }
}
