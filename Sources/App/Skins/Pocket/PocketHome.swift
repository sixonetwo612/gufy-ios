import SwiftUI

// Pocket: Home. The artist's name and a small glass capsule with Home / Library / Search at the top; below it
// five covers standing in a row in 3D (the era in focus faces you, its neighbours turn away) with their
// reflections, the era's logo and a facts line, then a short bold menu. The mini-player sits over the wheel
// that peeks from the bottom edge; turning the wheel flips through the covers (a haptic tick each), the hub
// opens the era in focus.
// The last menu row shuffles the whole library.
// Not built (no destination in the models): Unreleased and Pendants rows.
struct PocketHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    @Environment(\.scenePhase) private var scenePhase
    @State private var focus: Int

    private let peek: CGFloat = 150

    init(model: HomeScreenModel) {
        self.model = model
        // Start on the playing era when there is one.
        _focus = State(initialValue: model.eras.firstIndex(where: { $0.isPlaying }) ?? 0)
    }

    private var current: Int { min(max(0, focus), max(0, model.eras.count - 1)) }
    private var focused: HomeEra? { model.eras.indices.contains(current) ? model.eras[current] : nil }
    private var visualEra: SkinEraArt { focused?.era ?? model.playing ?? .sample }

    private var mayAnimate: Bool {
        StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: true,
                             sceneActive: scenePhase == .active, thumbnail: thumbnail)
    }

    var body: some View {
        let p = PocketPalette(visualEra)
        GeometryReader { geo in
            let s = geo.size.width / 393
            // Room the mini-player and the wheel take above the bottom safe area.
            let dockHeight = max(0, peek + (model.playing != nil && model.playingSong != nil ? 60 : 0)
                                    - geo.safeAreaInsets.bottom)
            // The covers shrink (not below 60%) so the whole menu fits above the dock. 464 is the height of
            // everything else: top row, title, seven menu rows. 228 is the covers' height at full size.
            let coverScale = max(0.6, min(s, (geo.size.height - dockHeight - 464) / 228))
            ZStack(alignment: .bottom) {
                PocketWash(era: visualEra, palette: p)
                ScrollView {
                    VStack(spacing: 0) {
                        topRow(p)
                        hero(s: coverScale)
                        titleBlock(p)
                            .padding(.top, -24)   // the logo stands on the reflections
                        menu(p)
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
                // The page ends above the dock: on short phones the menu scrolls and never slides under it.
                .padding(.bottom, dockHeight)
                dock(p, width: geo.size.width)
            }
            .foregroundStyle(p.ink)
        }
        .allowsHitTesting(!thumbnail)
    }

    private func go(_ i: Int) {
        guard model.eras.indices.contains(i), i != current else { return }
        if mayAnimate { withAnimation(.easeOut(duration: 0.2)) { focus = i } } else { focus = i }
    }

    // MARK: top

    private func topRow(_ p: PocketPalette) -> some View {
        HStack(spacing: 8) {
            Text(model.artistName).font(pocketFont(30, .bold)).tracking(-0.6).lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
            Spacer(minLength: 4)
            SkinHomeTabRow(model: model, font: pocketFont(11, .medium), on: p.accent, off: p.dim, itemWidth: 56)
                .padding(.horizontal, 6)
                .pocketGlass(p, corner: 22)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(minHeight: 56)
    }

    // MARK: the standing covers

    private func hero(s: CGFloat) -> some View {
        ZStack {
            ForEach(-2...2, id: \.self) { off in
                let i = current + off
                if model.eras.indices.contains(i) {
                    let near = abs(off) == 2 ? 130.0 : (off == 0 ? 190.0 : 156.0)
                    Button { if off == 0 { open() } else { go(i) } } label: {
                        PocketCoverTile(era: model.eras[i].era, side: near * s)
                            .rotation3DEffect(.degrees(off == 0 ? 0 : (off < 0 ? -48 : 48)),
                                              axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                            .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
                    }
                    .buttonStyle(.plain)
                    .offset(x: CGFloat(off) * 100 * s - (abs(off) == 2 ? CGFloat(off) * 6 * s : 0))
                    .zIndex(off == 0 ? 10 : Double(5 - abs(off)))
                    .accessibilityLabel(off == 0 ? "Open \(model.eras[i].era.title)" : "Show \(model.eras[i].era.title)")
                    .accessibilityIdentifier("pocketCover.\(off)")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190 * s * 1.2 + 10)
        .clipped()
        .padding(.top, 10)
    }

    private func open() {
        if let f = focused { model.openAlbum(f.id) }
    }

    private func titleBlock(_ p: PocketPalette) -> some View {
        VStack(spacing: 4) {
            SkinArtView(era: visualEra, slot: .logo, skin: PocketSkin.skin, titleSize: 30)
                .frame(maxWidth: 230)
                .frame(height: 54)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
            if let f = focused {
                Text(facts(f)).font(pocketFont(13)).foregroundStyle(p.dim).lineLimit(1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private func facts(_ f: HomeEra) -> String {
        var line = "\(f.songCount) \(f.songCount == 1 ? "song" : "songs")"
        if let y = f.year { line += ", \(y)" }
        if f.isPlaying { line += ", playing now" }
        return line
    }

    // MARK: menu

    private func menu(_ p: PocketPalette) -> some View {
        VStack(spacing: 0) {
            menuRow(p, "Eras", count: model.eras.count, selected: true, id: "pocketMenu.eras") { open() }
            menuRow(p, "Songs", count: model.totalSongs, selected: false, id: "pocketMenu.songs", action: model.openLibrary)
            menuRow(p, "Search", count: nil, selected: false, id: "pocketMenu.search", action: model.openSearch)
            menuRow(p, "Settings", count: nil, selected: false, id: "skinSettings", action: model.openSettings)
            menuRow(p, "Shuffle songs", count: nil, selected: false, icon: "shuffle", id: "pocketMenu.shuffle",
                    action: model.shuffleAll)
            menuRow(p, "Made for you", count: nil, selected: false, icon: "sparkles", id: "skinMadeForYou",
                    action: model.openMadeForYou)
            menuRow(p, "Album shelf", count: nil, selected: false, icon: "cube", id: "skinShelf",
                    action: model.openShelf)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func menuRow(_ p: PocketPalette, _ title: String, count: Int?, selected: Bool,
                         icon: String = "chevron.right", id: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(pocketFont(18, .bold)).tracking(-0.2)
                Spacer()
                if let c = count { Text("\(c)").font(pocketFont(14, .medium).monospacedDigit()).foregroundStyle(p.dim) }
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.dim)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .background {
                if selected { Color.clear.pocketGlass(p, corner: 16) }
            }
            .overlay(alignment: .bottom) {
                if !selected { Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 14) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: bottom: mini-player over the peeking wheel

    private func dock(_ p: PocketPalette, width: CGFloat) -> some View {
        let d = min(300 * width / 393, width * 0.78)
        return VStack(spacing: 8) {
            if let era = model.playing, let song = model.playingSong { mini(p, era, song) }
            PocketWheel(
                palette: p, size: d, ticks: model.eras.count, lit: current,
                hubAction: PocketMark(label: "Open the era in focus", id: "pocketHub") { open() },
                onSpin: { step in go(min(model.eras.count - 1, max(0, current + step))) },
                inner: { EmptyView() },
                hub: { PocketHubArt(era: visualEra) })
                .frame(width: width, height: d)
                .frame(height: peek, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func mini(_ p: PocketPalette, _ era: SkinEraArt, _ song: SkinSong) -> some View {
        HStack(spacing: 8) {
            SkinHomeMiniOpen(model: model) {
                HStack(spacing: 10) {
                    SkinArtView(era: era, slot: .cover, contentMode: .fill)
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                    Text(song.title).font(pocketFont(14, .bold)).lineLimit(1)
                    Text(song.artist).font(pocketFont(12)).foregroundStyle(p.dim).lineLimit(1)
                    Spacer(minLength: 4)
                }
                .frame(minHeight: 44)
            }
            SkinHomePlayPause(model: model, color: .white, size: 18)
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .pocketGlass(p, corner: 26)
        .padding(.horizontal, 16)
    }
}
