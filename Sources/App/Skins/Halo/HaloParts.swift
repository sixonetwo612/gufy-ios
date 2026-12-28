import SwiftUI
import UIKit

// Halo: shared parts. The signature is the edge light: short bars standing in from the rounded edge of the
// screen. Not yet played = thin and dim white; played = bright era colour with a small glow; a white dot is the
// playhead. A blurred copy of the played bars (the "spill") lights the picture. The light only moves while the
// song plays (the screen's progress reader drives it) and is a plain static line drawing when the screen is still.
// Mockups: gufy_ios-next docs/design/round3/13-halo.

/// Every size, spacing and number of the look in one place.
enum HaloToken {
    // edge light
    static let edgeInset: CGFloat = 6        // from the screen edge to the outer end of a bar
    static let cornerRadius: CGFloat = 49    // the phone's screen corner, less the inset
    static let barSpacing: CGFloat = 5
    static let unplayedWidth: CGFloat = 1.3
    static let playedWidth: CGFloat = 2.3
    static let partPlayedWidth: CGFloat = 3  // album and Home: a heard part must read clearly
    static let unplayedLength: CGFloat = 6   // plus up to 14 with the song's energy
    static let playedLength: CGFloat = 10    // plus up to 16
    static let partLength: CGFloat = 16
    static let currentPartLength: CGFloat = 26
    static let headRadius: CGFloat = 4.5
    static let glowRadius: CGFloat = 5
    static let spillBlur: CGFloat = 14
    static let spillWidth: CGFloat = 6
    static let touchBand: CGFloat = 40       // how far in from the edge a drag or tap counts
    static let partGap: CGFloat = 5
    static let headInPart: Double = 0.5      // where the dot sits inside the current part (album, Home)

    // layout (4 / 8 scale)
    static let margin: CGFloat = 34          // text and buttons stay this far from every edge
    static let capsuleHeight: CGFloat = 56
    static let capsuleWidth: CGFloat = 232
    static let miniHeight: CGFloat = 56
    static let tabHeight: CGFloat = 44
    static let rowHeight: CGFloat = 52

    // type: Inter Tight, five sizes
    static let sizeTitle: CGFloat = 30
    static let sizeRow: CGFloat = 17
    static let sizeButton: CGFloat = 15
    static let sizeMeta: CGFloat = 14
    static let sizeSmall: CGFloat = 13
    static let sizeTab: CGFloat = 11

    // colours
    static let iceBlue = RGBColor(r: 0.663, g: 0.812, b: 0.910)  // when the era's colour is unknown
}

enum HaloStyle {
    static let look = LookSkin.halo
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Font.skin(look, size: size, weight: weight) }

    private static func hsb(_ tint: RGBColor?) -> (h: CGFloat, s: CGFloat) {
        let t = tint ?? HaloToken.iceBlue
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s)
    }

    /// The era's colour, brought up to a bright clear tone.
    static func accent(_ tint: RGBColor?) -> Color {
        let (h, s) = hsb(tint)
        return Color(hue: Double(h), saturation: Double(min(0.85, max(0.35, s))), brightness: 1)
    }

    /// The lit bars: the accent mixed 62% / 38% with white.
    static func lit(_ tint: RGBColor?) -> Color {
        let (h, s) = hsb(tint)
        let sat = min(0.85, max(0.35, s)) * 0.62
        return Color(hue: Double(h), saturation: Double(sat), brightness: 1)
    }

    /// The era's colour taken down to near black: the ground and the fades.
    static func dark(_ tint: RGBColor?, level: Double = 0.06) -> Color {
        let (h, s) = hsb(tint)
        return Color(hue: Double(h), saturation: Double(min(0.6, s * 0.7)), brightness: level)
    }
}

// MARK: phones with a home button

/// Square screens with no bottom inset: the edge ring would cross the status bar and the bottom controls.
/// The three Halo screens share this rule. Everywhere else both numbers are 0.
struct HaloFit {
    /// How far bottom controls move up to sit inside the ring.
    let lift: CGFloat
    /// How far down the ring starts, so it stays under the status bar.
    let ringTop: CGFloat

    @MainActor init(safeTop: CGFloat, thumbnail: Bool) {
        // Asked of the window: a screen's own bottom inset also counts its mini player.
        // Thumbnails keep the normal layout on every phone.
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let square = !thumbnail && scene?.keyWindow?.safeAreaInsets.bottom == 0
        lift = square ? HaloToken.edgeInset + HaloToken.currentPartLength + 4 : 0
        ringTop = square ? safeTop : 0
    }
}

// MARK: text

extension View {
    /// A soft shadow under text on art (never a panel). Left out when still: the fades are enough there.
    func haloShadow(_ tint: RGBColor?) -> some View { modifier(HaloTextShadow(tint: tint)) }
}

private struct HaloTextShadow: ViewModifier {
    let tint: RGBColor?
    @Environment(\.stillLook) private var still
    func body(content: Content) -> some View {
        if still {
            content
        } else {
            let d = HaloStyle.dark(tint, level: 0.04)
            content.shadow(color: d.opacity(0.8), radius: 1, y: 1).shadow(color: d.opacity(0.55), radius: 7)
        }
    }
}

// MARK: the edge, as a path of points

/// A rounded rectangle walked as one line. Distance 0 is the bottom middle; it runs clockwise on screen:
/// left along the bottom, up the left side, across the top, down the right side, back to the bottom middle.
struct HaloEdge {
    private enum Piece {
        case line(from: CGPoint, to: CGPoint, inward: CGVector)
        case arc(center: CGPoint, start: CGFloat)   // a quarter turn, `start` in radians (y points down)
    }
    private var pieces: [Piece] = []
    private var lengths: [CGFloat] = []
    let perimeter: CGFloat
    private let radius: CGFloat

    init(size: CGSize, inset: CGFloat = HaloToken.edgeInset, corner: CGFloat = HaloToken.cornerRadius) {
        let minX = inset, minY = inset
        let maxX = max(inset + 2, size.width - inset), maxY = max(inset + 2, size.height - inset)
        let r = max(1, min(corner, (maxX - minX) / 2, (maxY - minY) / 2))
        radius = r
        let cx = (minX + maxX) / 2
        let pi = CGFloat.pi
        pieces = [
            .line(from: CGPoint(x: cx, y: maxY), to: CGPoint(x: minX + r, y: maxY), inward: CGVector(dx: 0, dy: -1)),
            .arc(center: CGPoint(x: minX + r, y: maxY - r), start: pi / 2),
            .line(from: CGPoint(x: minX, y: maxY - r), to: CGPoint(x: minX, y: minY + r), inward: CGVector(dx: 1, dy: 0)),
            .arc(center: CGPoint(x: minX + r, y: minY + r), start: pi),
            .line(from: CGPoint(x: minX + r, y: minY), to: CGPoint(x: maxX - r, y: minY), inward: CGVector(dx: 0, dy: 1)),
            .arc(center: CGPoint(x: maxX - r, y: minY + r), start: pi * 1.5),
            .line(from: CGPoint(x: maxX, y: minY + r), to: CGPoint(x: maxX, y: maxY - r), inward: CGVector(dx: -1, dy: 0)),
            .arc(center: CGPoint(x: maxX - r, y: maxY - r), start: 0),
            .line(from: CGPoint(x: maxX - r, y: maxY), to: CGPoint(x: cx, y: maxY), inward: CGVector(dx: 0, dy: -1)),
        ]
        lengths = pieces.map { piece in
            switch piece {
            case let .line(a, b, _): return hypot(b.x - a.x, b.y - a.y)
            case .arc: return r * pi / 2
            }
        }
        perimeter = max(1, lengths.reduce(0, +))
    }

    /// The point on the edge at distance `s`, and the direction pointing into the screen.
    func sample(_ distance: CGFloat) -> (point: CGPoint, inward: CGVector) {
        var s = distance.truncatingRemainder(dividingBy: perimeter)
        if s < 0 { s += perimeter }
        for index in pieces.indices {
            let piece = pieces[index], length = lengths[index]
            if s <= length || index == pieces.count - 1 {
                let f = length > 0 ? min(1, s / length) : 0
                switch piece {
                case let .line(a, b, inward):
                    return (CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), inward)
                case let .arc(c, start):
                    let angle = start + f * .pi / 2
                    let dx = cos(angle), dy = sin(angle)
                    return (CGPoint(x: c.x + radius * dx, y: c.y + radius * dy), CGVector(dx: -dx, dy: -dy))
                }
            }
            s -= length
        }
        return (.zero, CGVector(dx: 0, dy: -1))
    }

    /// The distance of the edge point nearest to `p` (for a finger on the edge).
    func nearest(to p: CGPoint) -> CGFloat {
        var best: CGFloat = 0
        var bestD = CGFloat.greatestFiniteMagnitude
        let steps = 720
        for i in 0..<steps {
            let s = perimeter * CGFloat(i) / CGFloat(steps)
            let q = sample(s).point
            let d = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
            if d < bestD { bestD = d; best = s }
        }
        return best
    }
}


// MARK: the edge divided into parts

/// Where each part of the light sits on the edge. One part = a song's whole length (Now Playing); several
/// parts = the songs of an album or the eras of Home, sized by `weights`, with a small gap between them.
struct HaloLayout {
    let edge: HaloEdge
    let starts: [CGFloat]
    let lengths: [CGFloat]
    let single: Bool

    init(size: CGSize, weights: [Double], gap: CGFloat = HaloToken.partGap) {
        edge = HaloEdge(size: size)
        let w = weights.isEmpty ? [1.0] : weights.map { max(0.0001, $0) }
        single = w.count == 1
        let gaps = single ? 0 : gap * CGFloat(w.count)
        let usable = max(1, edge.perimeter - gaps)
        let total = w.reduce(0, +)
        var x: CGFloat = single ? 0 : gap / 2
        var s: [CGFloat] = [], l: [CGFloat] = []
        for weight in w {
            let len = usable * CGFloat(weight / total)
            s.append(x); l.append(len)
            x += len + (single ? 0 : gap)
        }
        starts = s; lengths = l
    }

    /// Distance of the playhead. Song: the progress along the whole edge. Parts: inside the current part,
    /// nil when no part is current (nothing is lit).
    func head(current: Int?, progress: Double) -> CGFloat? {
        let p = CGFloat(min(1, max(0, progress.isFinite ? progress : 0)))
        if single { return p * edge.perimeter }
        guard let c = current, starts.indices.contains(c) else { return nil }
        return starts[c] + p * lengths[c]
    }

    /// The part under distance `s`.
    func part(at s: CGFloat) -> Int {
        for i in starts.indices where s < starts[i] + lengths[i] + HaloToken.partGap / 2 { return i }
        return max(0, starts.count - 1)
    }
}

// MARK: touch

enum HaloTouch {
    case none
    case scrub((Double) -> Void)   // drag along the edge, called once with 0...1 when the finger lifts
    case pick((Int) -> Void)       // tap a part
}

/// The ring along the screen edge where a touch counts; the middle of the screen is left to everything else.
struct HaloBand: Shape {
    var width: CGFloat = HaloToken.touchBand
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect)
        p.addRect(rect.insetBy(dx: width, dy: width))
        return p
    }
}

// MARK: the edge light

struct HaloFrame: View {
    /// One weight = the song; several = parts (album songs, Home eras).
    var weights: [Double] = [1]
    var current: Int? = nil
    /// Song: fraction of the song played. Parts: fraction inside the current part.
    var progress: Double = 0
    /// Song energies for the bar heights (song only); nil = an even low line.
    var levels: [Double]? = nil
    var tint: RGBColor? = nil
    var touch: HaloTouch = .none

    @Environment(\.stillLook) private var still
    @Environment(\.skinThumbnail) private var thumbnail
    @State private var dragged: Double?

    var body: some View {
        GeometryReader { geo in
            let layout = HaloLayout(size: geo.size, weights: weights)
            let shown = dragged ?? progress
            let glow = !still
            ZStack {
                if glow {
                    Canvas { ctx, size in draw(&ctx, layout, shown: shown, spill: true) }
                        .blur(radius: HaloToken.spillBlur)
                        .blendMode(.screen)
                        .opacity(layout.single ? 0.5 : 0.75)
                        .fxMarker(.blur)
                }
                Canvas { ctx, size in draw(&ctx, layout, shown: shown, spill: false) }
            }
            .modifier(HaloTouchModifier(touch: touch, layout: layout, dragged: $dragged, enabled: !thumbnail))
        }
        .allowsHitTesting(!thumbnail)
        .accessibilityHidden(true)
    }

    /// One bar: a short line standing in from the edge at distance `s`.
    private func bar(_ layout: HaloLayout, _ s: CGFloat, length: CGFloat) -> Path {
        let (p, n) = layout.edge.sample(s)
        var path = Path()
        path.move(to: p)
        path.addLine(to: CGPoint(x: p.x + n.dx * length, y: p.y + n.dy * length))
        return path
    }

    private func draw(_ ctx: inout GraphicsContext, _ layout: HaloLayout, shown: Double, spill: Bool) {
        let head = layout.head(current: current, progress: shown)
        let spacing = HaloToken.barSpacing
        var off = Path(), on = Path(), cur = Path()
        for i in layout.starts.indices {
            let count = max(1, Int((layout.lengths[i] / spacing).rounded()))
            let step = layout.lengths[i] / CGFloat(count)
            // song mode: bar heights follow the song's energy
            let energy = layout.single ? SongShape.bars(energy: levels ?? [Double](repeating: 0.25, count: count), count: count) : []
            for k in 0..<count {
                let s = layout.starts[i] + (CGFloat(k) + 0.5) * step
                let lit = head.map { s <= $0 } ?? false
                if layout.single {
                    let e = CGFloat(energy[k])
                    if lit { on.addPath(bar(layout, s, length: HaloToken.playedLength + 16 * e)) }
                    else { off.addPath(bar(layout, s, length: HaloToken.unplayedLength + 14 * e)) }
                } else if i == current {
                    cur.addPath(bar(layout, s, length: HaloToken.currentPartLength))
                } else if lit {
                    on.addPath(bar(layout, s, length: HaloToken.partLength))
                } else {
                    off.addPath(bar(layout, s, length: HaloToken.partLength * 0.55))
                }
            }
        }
        let playedWidth = layout.single ? HaloToken.playedWidth : HaloToken.partPlayedWidth
        let color = HaloStyle.lit(tint)
        if spill {
            // only the lit bars, fat; the caller blurs this copy
            let accent = HaloStyle.accent(tint)
            let style = StrokeStyle(lineWidth: HaloToken.spillWidth, lineCap: .round)
            ctx.stroke(on, with: .color(accent), style: style)
            ctx.stroke(cur, with: .color(accent), style: style)
            return
        }
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round) }
        ctx.stroke(off, with: .color(.white.opacity(layout.single ? 0.30 : 0.26)), style: round(HaloToken.unplayedWidth))
        if still {
            // still: plain lines, no glow
            ctx.stroke(on, with: .color(color), style: round(playedWidth))
            ctx.stroke(cur, with: .color(color), style: round(playedWidth))
        } else {
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: HaloStyle.accent(tint), radius: HaloToken.glowRadius))
                layer.stroke(on, with: .color(color), style: round(playedWidth))
                layer.stroke(cur, with: .color(color), style: round(playedWidth))
            }
        }
        // the playhead
        if let head {
            let p = layout.edge.sample(head)
            let center = CGPoint(x: p.point.x + p.inward.dx * 3, y: p.point.y + p.inward.dy * 3)
            let r = HaloToken.headRadius
            let dot = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
            if still {
                ctx.fill(dot, with: .color(.white))
            } else {
                ctx.drawLayer { layer in
                    layer.addFilter(.shadow(color: HaloStyle.accent(tint), radius: 8))
                    layer.fill(dot, with: .color(.white))
                }
            }
        }
    }
}

/// Drag to seek (Now Playing) or tap a part (album, Home), only in the band along the edge.
private struct HaloTouchModifier: ViewModifier {
    let touch: HaloTouch
    let layout: HaloLayout
    @Binding var dragged: Double?
    let enabled: Bool

    func body(content: Content) -> some View {
        switch touch {
        case .none:
            content.allowsHitTesting(false)
        case .scrub(let seek):
            content
                .contentShape(HaloBand(), eoFill: true)
                // a 8 pt minimum so a plain hold on the edge still reaches the swap-look hold
                .gesture(DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        guard enabled else { return }
                        dragged = Double(layout.edge.nearest(to: v.location) / layout.edge.perimeter)
                    }
                    .onEnded { v in
                        guard enabled else { return }
                        seek(Double(layout.edge.nearest(to: v.location) / layout.edge.perimeter))
                        dragged = nil
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    })
        case .pick(let pick):
            content
                .contentShape(HaloBand(), eoFill: true)
                .gesture(SpatialTapGesture().onEnded { v in
                    guard enabled else { return }
                    pick(layout.part(at: layout.edge.nearest(to: v.location)))
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                })
        }
    }
}

// MARK: the picture

/// The era's picture, full-bleed and sharp: the scene when there is one, else the cover (never blurred, never
/// warped). In the Saver look: black ground with the cover small in the middle.
struct HaloPicture: View {
    let era: SkinEraArt
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        ZStack {
            if saverLook {
                Color.black
                SkinArtView(era: era, slot: .cover, contentMode: .fit).padding(.horizontal, 48)
            } else {
                HaloStyle.dark(era.tint)
                GeometryReader { geo in
                    SkinArtView(era: era, slot: slot, contentMode: .fill, skin: HaloStyle.look)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var slot: SkinArtSlot { era.source(.scene) == .scene ? .scene : .cover }
}

/// A dark fade from clear to the era's near-black: `from` and `to` are fractions of the height.
struct HaloFade: View {
    let tint: RGBColor?
    var from: Double = 0.55
    var to: Double = 1
    var depth: Double = 0.88
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let d = saverLook ? Color.black : HaloStyle.dark(tint, level: 0.04)
        LinearGradient(stops: [.init(color: d.opacity(0), location: from),
                               .init(color: d.opacity(depth * 0.6), location: from + (to - from) * 0.5),
                               .init(color: d.opacity(depth), location: to)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

// MARK: album row

/// One song on the album: number, title, length; the playing song in the era colour with its credit.
struct HaloTrackRow: View {
    let song: SkinSong
    let index: Int
    let playing: Bool
    let tint: RGBColor?
    let action: () -> Void

    var body: some View {
        let accent = HaloStyle.accent(tint)
        Button(action: action) {
            HStack(spacing: 16) {
                Group {
                    if playing { Image(systemName: "waveform").foregroundStyle(accent) }
                    else { Text("\(song.number ?? index + 1)").foregroundStyle(.white.opacity(0.62)) }
                }
                .font(HaloStyle.font(HaloToken.sizeSmall, .medium).monospacedDigit())
                .frame(width: 24, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                        .font(HaloStyle.font(HaloToken.sizeRow, playing ? .semibold : .regular))
                        .foregroundStyle(playing ? accent : .white)
                        .lineLimit(1)
                    if playing {
                        Text(song.credit).font(HaloStyle.font(HaloToken.sizeMeta, .medium))
                            .foregroundStyle(.white.opacity(0.82)).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(SkinText.clock(song.duration))
                    .font(HaloStyle.font(HaloToken.sizeMeta, .medium).monospacedDigit())
                    .foregroundStyle(playing ? accent : .white.opacity(0.62))
            }
            .frame(minHeight: HaloToken.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .haloShadow(tint)
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}

/// A small dark pill behind text that sits on the picture (song times, the album facts).
struct HaloPill: ViewModifier {
    let tint: RGBColor?
    @Environment(\.saverLook) private var saverLook

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(saverLook ? Color.black : HaloStyle.dark(tint, level: 0.04).opacity(0.65)))
            .haloShadow(tint)
    }
}
