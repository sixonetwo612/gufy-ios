import SwiftUI

// Pocket: the album page, a split screen. Left: the name logo, the facts, a Play button and the song list
// (Shuffle songs first, the playing row on a glass bar). Right: a tall art window with rounded left corners
// that bleeds off the edge; the era's cut-out figure steps over the split line when the era has one.
// Bottom: the wheel peeking, one rim tick per song. Turning it moves the highlighted row; the hub plays it;
// Menu goes back.
struct PocketAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @EnvironmentObject private var player: PlayerModel
    /// The row the wheel is on.
    @State private var selected: Int = 0
    @State private var started = false

    private let peek: CGFloat = 150

    private var hasMini: Bool { player.currentTrack != nil && !thumbnail }

    private var playingIndex: Int? { model.tracks.firstIndex { $0.id == model.playingID } }

    var body: some View {
        let p = PocketPalette(model.era)
        GeometryReader { geo in
            let s = geo.size.width / 393
            let split = 232 * s
            ScrollViewReader { proxy in
                ZStack(alignment: .bottom) {
                    PocketWash(era: model.era, palette: p)
                    artWindow(p, width: geo.size.width - split + 12, height: geo.size.height - peek + 20, s: s)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    // a soft shade on the left, so titles and times read on any art
                    LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.35), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: split + 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    leftColumn(p, width: split)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    dock(p, proxy: proxy, width: geo.size.width)
                }
                .foregroundStyle(p.ink)
            }
        }
        .allowsHitTesting(!thumbnail)
        .onAppear {
            if !started {
                started = true
                selected = playingIndex ?? 0
            }
        }
    }

    // MARK: right: the art window

    private func artWindow(_ p: PocketPalette, width: CGFloat, height: CGFloat, s: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 28, bottomTrailingRadius: 0,
                                           topTrailingRadius: 0, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            SkinArtView(era: model.era, slot: .cover, contentMode: .fill)
                .frame(width: width, height: height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 1))
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottomLeading) { figure(s: s, width: width) }
        .accessibilityHidden(true)
    }

    /// The cut-out figure stands on the window's lower part. It stays inside the window, so it never
    /// covers the song list's times.
    @ViewBuilder private func figure(s: CGFloat, width: CGFloat) -> some View {
        if model.era.source(.figure) == .figure {
            ZStack(alignment: .bottom) {
                if !saverLook {
                    Ellipse().fill(RadialGradient(colors: [.black.opacity(0.55), .clear], center: .center,
                                                  startRadius: 0, endRadius: 90 * s))
                        .frame(width: min(220 * s, width), height: 36 * s)
                        .offset(y: 10 * s)
                }
                SkinArtView(era: model.era, slot: .figure, contentMode: .fit)
                    .frame(width: min(250 * s, width), height: 340 * s)
            }
            .offset(y: -6)
            .allowsHitTesting(false)
        }
    }

    // MARK: left: header and list

    private func leftColumn(_ p: PocketPalette, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(p)
            list(p)
        }
        .frame(width: width)
    }

    private func header(_ p: PocketPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                if let back = model.back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back").accessibilityIdentifier("skinBackButton")
                }
                Spacer()
            }
            .frame(height: 44)
            SkinArtView(era: model.era, slot: .logo, skin: PocketSkin.skin, titleSize: 28)
                .frame(maxWidth: 190, maxHeight: 52, alignment: .leading)
                .padding(.leading, 16)
                .shadow(color: .black.opacity(0.55), radius: 5, y: 2)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(model.facts.enumerated()), id: \.offset) { i, line in
                    Text(line).font(pocketFont(i == 0 ? 14 : 12, i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? p.ink : p.dim).lineLimit(1)
                }
            }
            .padding(.leading, 16).padding(.top, 2)
            Button(action: model.playAll) {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                    Text("Play").font(pocketFont(15, .bold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Capsule().fill(p.accent))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("albumPlay")
            .padding(.leading, 16).padding(.top, 8).padding(.bottom, 4)
        }
    }

    private func list(_ p: PocketPalette) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Button(action: model.shuffle) {
                    HStack(spacing: 8) {
                        Image(systemName: "shuffle").font(.system(size: 14, weight: .semibold))
                        Text("Shuffle songs").font(pocketFont(14, .bold))
                        Spacer()
                    }
                    .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("albumShuffle")
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                    row(p, song, i).id(i)
                }
            }
            .padding(.leading, 8).padding(.trailing, 14)
            .padding(.bottom, peek + 24 + (hasMini ? 72 : 0))
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .trailing) { scrollTick(p) }
        // The list fades out under the wheel.
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.0),
                                     .init(color: .black, location: 0.8),
                                     .init(color: .clear, location: 1.0)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func row(_ p: PocketPalette, _ song: SkinSong, _ i: Int) -> some View {
        let on = song.id == model.playingID
        let picked = i == selected && !on
        return Button { selected = i; model.play(i) } label: {
            HStack(spacing: 8) {
                Group {
                    if on { Image(systemName: "play.fill").foregroundStyle(p.accent) }
                    else { Text("\(song.number ?? i + 1)").foregroundStyle(p.dim) }
                }
                .font(pocketFont(12, .medium).monospacedDigit())
                .frame(width: 16)
                Text(song.title).font(pocketFont(14, .bold)).lineLimit(1)
                if let v = song.version { Text(v).font(pocketFont(10, .semibold)).foregroundStyle(p.accent) }
                Spacer(minLength: 4)
                Text(SkinText.clock(song.duration)).font(pocketFont(12).monospacedDigit()).foregroundStyle(p.dim)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .background {
                if on { Color.clear.pocketGlass(p, corner: 14, glow: true) }
                else if picked { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12)) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(i)")
    }

    /// A thin tick at the list's right edge showing where the wheel is.
    private func scrollTick(_ p: PocketPalette) -> some View {
        GeometryReader { geo in
            let n = max(1, model.tracks.count - 1)
            let travel = max(0, geo.size.height * 0.8 - 40)
            Capsule().fill(p.accent.opacity(0.9)).frame(width: 3, height: 40)
                .offset(x: geo.size.width - 6, y: travel * CGFloat(selected) / CGFloat(n))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: bottom: the mini player over the peeking wheel

    private func dock(_ p: PocketPalette, proxy: ScrollViewProxy, width: CGFloat) -> some View {
        let ground = saverLook ? Color.black : p.night
        return VStack(spacing: 8) {
            if hasMini {
                SkinAlbumMini(style: .look(.pocket, era: model.era))
                    .padding(.horizontal, 16)
            }
            wheel(p, proxy: proxy, width: width)
        }
        .background {
            // solid behind the mini player, so the song list never shows through
            if hasMini {
                ground.overlay(alignment: .top) {
                    LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16).offset(y: -16)
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func wheel(_ p: PocketPalette, proxy: ScrollViewProxy, width: CGFloat) -> some View {
        let d = min(300 * width / 393, width * 0.78)
        return PocketWheel(
            palette: p, size: d, ticks: model.tracks.count, lit: selected,
            menu: model.back.map { PocketMark(label: "Back", id: nil, action: $0) },
            hubAction: PocketMark(label: "Play the highlighted song", id: "pocketHub") {
                if model.tracks.indices.contains(selected) { model.play(selected) } else { model.playAll() }
            },
            onSpin: { step in
                guard !model.tracks.isEmpty else { return }
                selected = min(model.tracks.count - 1, max(0, selected + step))
                proxy.scrollTo(selected, anchor: .center)
            },
            inner: { EmptyView() },
            hub: { PocketHubArt(era: model.era) })
            .frame(width: width, height: d)
            .frame(height: peek, alignment: .top)
            .clipped()
            .contentShape(Rectangle())
    }
}
