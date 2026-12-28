import SwiftUI
import UIKit

// Wheel: Home. A big glass ring with fine tick marks rises from the bottom; each era's pendant rides on it
// and the thumb turns it (a soft click per pendant). The centred pendant is the era shown above: its logo
// and a glass panel listing the eras. In the hub: the playing song's round cover with play/pause, and the places.
struct WheelHomeView: View {
    let model: HomeScreenModel

    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @Environment(\.scenePhase) private var scenePhase
    /// Which era is at the top of the ring, as a position that moves smoothly while dragging.
    @State private var turn: Double
    @State private var dragStart: Double?

    /// Degrees between two neighbouring pendants on the ring.
    private let stepDegrees = 23.0

    init(model: HomeScreenModel) {
        self.model = model
        // Start on the playing era when there is one.
        let start = model.eras.firstIndex(where: { $0.isPlaying }) ?? 0
        _turn = State(initialValue: Double(start))
    }

    /// Turning and fading may only animate when the Saver / Reduce Motion / pause rules allow it.
    private var mayAnimate: Bool {
        StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: model.isPlaying,
                             sceneActive: scenePhase == .active, thumbnail: thumbnail)
    }

    private var focus: Int {
        guard !model.eras.isEmpty else { return 0 }
        return min(model.eras.count - 1, max(0, Int(turn.rounded())))
    }

    private var visualEra: SkinEraArt {
        model.eras.indices.contains(focus) ? model.eras[focus].era : (model.playing ?? .sample)
    }

    var body: some View {
        let p = WheelPalette(visualEra)
        GeometryReader { geo in
            let s = geo.size.width / 393
            ZStack(alignment: .bottom) {
                WheelBackground(era: visualEra, palette: p, veil: [0.5, 0.1, 0.0, 0.3])
                    .id(model.eras.indices.contains(focus) ? model.eras[focus].id : "none")
                    .transition(.opacity)
                topContent(p)
                    // ends above the wheel's top cover, which reaches 443 (x s) up from the screen's bottom
                    .frame(maxHeight: max(0, geo.size.height + geo.safeAreaInsets.bottom - 443 * s - 8),
                           alignment: .top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                VStack(spacing: 4) {
                    settingsGear
                    SkinShelfButton(model: model) { doorIcon("cube") }
                    SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.trailing, 8)
                wheelLayer(p, width: geo.size.width, s: s)
                    .ignoresSafeArea(edges: .bottom)
                hub(p)
            }
            .animation(mayAnimate ? .easeOut(duration: 0.25) : nil, value: focus)
            .fxMarker(.motion, active: mayAnimate)
            .foregroundStyle(p.ink)
        }
        .onChange(of: focus) {
            if !thumbnail { UISelectionFeedbackGenerator().selectionChanged() }
        }
        .allowsHitTesting(!thumbnail)
    }

    // MARK: top: logo and the era panel

    private func topContent(_ p: WheelPalette) -> some View {
        VStack(spacing: 14) {
            SkinArtView(era: visualEra, slot: .logo, skin: WheelSkin.skin, titleSize: 34)
                .frame(maxWidth: 280, maxHeight: 64)
                .shadow(color: .black.opacity(0.6), radius: 8, y: 2)
                .padding(.top, 8)
            eraPanel(p)
                .frame(maxWidth: 240)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
        }
    }

    /// The era list in its glass card. When all of it does not fit above the wheel (small phones), it scrolls.
    private func eraPanel(_ p: WheelPalette) -> some View {
        ViewThatFits(in: .vertical) {
            eraRows(p)
                .modifier(WheelHomePanel(palette: p, still: still))
            ScrollViewReader { list in
                ScrollView(.vertical) { eraRows(p) }
                    // keep the centred era in sight
                    .onAppear { showFocus(list) }
                    .onChange(of: focus) { showFocus(list) }
            }
            .modifier(WheelHomePanel(palette: p, still: still))
        }
    }

    private func showFocus(_ list: ScrollViewProxy) {
        if model.eras.indices.contains(focus) { list.scrollTo(model.eras[focus].id, anchor: .center) }
    }

    /// Up to four eras around the centred one. Tap opens that album.
    private func eraRows(_ p: WheelPalette) -> some View {
        let n = model.eras.count
        let first = max(0, min(focus - 1, n - 4))
        let rows = Array(model.eras.enumerated()).filter { $0.offset >= first && $0.offset < first + 4 }
        return VStack(spacing: 0) {
            ForEach(rows, id: \.element.id) { i, item in
                let on = i == focus
                Button { model.openAlbum(item.id) } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .strokeBorder(on ? p.accent : p.dim, lineWidth: 1)
                            .background(Circle().fill(on ? p.accent : Color.clear))
                            .frame(width: 8, height: 8)
                            .padding(.horizontal, 2)
                        Text(item.era.title).font(wheelFont(14, on ? .semibold : .regular)).lineLimit(1)
                            .foregroundStyle(on ? Color.white : p.ink)
                        Spacer(minLength: 6)
                        Text("\(item.songCount)").font(wheelFont(14).monospacedDigit()).foregroundStyle(p.dim)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.era.title), \(item.songCount) songs" + (item.isPlaying ? ", playing" : ""))
                .accessibilityIdentifier("skinHomeEra.\(i)")
            }
            Text("\(model.totalSongs) songs in all")
                .font(wheelFont(12)).foregroundStyle(p.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8).padding(.bottom, 4)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: 1) }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
    }

    // MARK: the ring

    private func wheelLayer(_ p: WheelPalette, width w: CGFloat, s: CGFloat) -> some View {
        let height = 424 * s
        let mid = 378 * s
        let n = model.eras.count
        let f = focus
        let lo = max(0, f - 3), hi = min(n - 1, f + 3)
        return ZStack {
            WheelRing(s: s, turnDegrees: -turn * stepDegrees)
                .frame(width: 840 * s, height: 840 * s)
                .position(x: w / 2, y: height)
            if n > 0 && lo <= hi {
                ForEach(Array(lo...hi), id: \.self) { i in
                    let dist = abs(Double(i) - turn)
                    let a = (Double(i) - turn) * stepDegrees * .pi / 180
                    let size = max(56, 130 - 40 * dist) * s
                    Button {
                        if i == f { model.openAlbum(model.eras[i].id) } else { snap(to: i) }
                    } label: {
                        WheelPendant(era: model.eras[i].era, size: size)
                            .shadow(color: .black.opacity(0.5), radius: 8, y: 8)
                            .frame(width: max(44, size), height: max(44, size))
                    }
                    .buttonStyle(.plain)
                    .opacity(dist > 2.6 ? 0 : 1)
                    .position(x: w / 2 + mid * CGFloat(sin(a)), y: height - mid * CGFloat(cos(a)))
                    .accessibilityLabel(i == f ? "Open \(model.eras[i].era.title)" : "Turn to \(model.eras[i].era.title)")
                }
            }
        }
        .frame(width: w, height: height)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    guard n > 1 else { return }
                    let start = dragStart ?? turn
                    dragStart = start
                    // About one pendant spacing of finger travel per era.
                    turn = min(Double(n - 1), max(0, start - Double(v.translation.width) / Double(150 * s)))
                }
                .onEnded { _ in
                    dragStart = nil
                    snap(to: focus)
                }
        )
    }

    private func snap(to i: Int) {
        withAnimation(mayAnimate ? .easeOut(duration: 0.2) : nil) { turn = Double(i) }
    }

    // MARK: hub: the playing cover and the places

    private func hub(_ p: WheelPalette) -> some View {
        VStack(spacing: 8) {
            if let playing = model.playing, let song = model.playingSong {
                Button(action: model.playPause) {
                    SkinArtView(era: playing, slot: .cover, contentMode: .fill, round: true)
                        .frame(width: 92, height: 92)
                        .clipShape(Circle())
                        .overlay(Circle().fill(p.night.opacity(0.38)))
                        .overlay(Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26, weight: .semibold)).foregroundStyle(.white))
                        .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? "Pause \(song.title)" : "Play \(song.title)")
                .accessibilityIdentifier("skinHomePlayPause")
                SkinHomeMiniOpen(model: model) {
                    Text(song.title).font(wheelFont(14, .semibold)).lineLimit(1)
                        .frame(maxWidth: 180, minHeight: 44)
                        .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                }
            }
            SkinHomeTabRow(model: model, font: wheelFont(12), on: p.accent, off: p.dim, itemWidth: 84)
                .padding(.horizontal, 10).padding(.vertical, 2)
                // the labels sit on their own solid panel, never on bare art
                .modifier(WheelHomePanel(palette: p, still: true))
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background { hubScrim(saverLook ? Color.black : p.night) }
    }

    /// Darkens the bottom of the screen behind the hub. It ends below the ring's pendants and takes no touches.
    private func hubScrim(_ night: Color) -> some View {
        LinearGradient(stops: [.init(color: night.opacity(0), location: 0),
                               .init(color: night.opacity(0.7), location: 0.45),
                               .init(color: night.opacity(0.92), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20))
            .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
    }

    /// Settings used to sit in the bottom row; it is a gear at the top right now.
    private var settingsGear: some View {
        Button(action: model.openSettings) {
            Image(systemName: "gearshape").font(.system(size: 20))
                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("skinSettings")
    }
}

/// The clear-glass ring: a frosted band, bright edges, and tick marks (long every fifth) that turn with the wheel.
struct WheelRing: View {
    let s: CGFloat
    let turnDegrees: Double
    @Environment(\.stillLook) private var still

    var body: some View {
        let band = 84 * s
        ZStack {
            // Frosted glass, or a flat dark band while still (Saver, Low Power Mode).
            if still {
                Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: band)
            } else {
                Circle().strokeBorder(.ultraThinMaterial, lineWidth: band).fxMarker(.blur)
            }
            Circle().strokeBorder(
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.42), location: 0),
                    .init(color: .white.opacity(0.12), location: 0.22),
                    .init(color: .white.opacity(0.10), location: 0.6),
                    .init(color: .white.opacity(0.18), location: 1),
                ], startPoint: .top, endPoint: .bottom),
                lineWidth: band)
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                lineWidth: 2)
            Circle().inset(by: band).strokeBorder(.white.opacity(0.22), lineWidth: 1)
            ticks
                .rotationEffect(.degrees(turnDegrees))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var ticks: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let k = size.width / 840
            for i in 0..<150 {
                let a = Double(i) / 150 * 2 * .pi
                let long = i % 5 == 0
                let r1 = (long ? 386.0 : 398.0) * k, r2 = 412.0 * k
                var path = Path()
                path.move(to: CGPoint(x: c.x + CGFloat(cos(a)) * r1, y: c.y + CGFloat(sin(a)) * r1))
                path.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * r2, y: c.y + CGFloat(sin(a)) * r2))
                ctx.stroke(path, with: .color(.white.opacity(long ? 0.95 : 0.6)), lineWidth: 1.2)
            }
        }
    }
}

/// The era panel's surface: clear glass, or a solid dark fill with a rim while still.
private struct WheelHomePanel: ViewModifier {
    let palette: WheelPalette
    let still: Bool
    @Environment(\.saverLook) private var saverLook

    func body(content: Content) -> some View {
        if still {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            content
                .background { shape.fill(saverLook ? Color.black : palette.night.opacity(0.92)) }
                .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 1) }
        } else {
            content.wheelGlass(palette, corner: 24).fxMarker(.blur)
        }
    }
}
