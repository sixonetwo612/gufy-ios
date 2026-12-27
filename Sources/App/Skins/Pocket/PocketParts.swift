import SwiftUI
import UIKit

// Shared pieces of the Pocket look: the font, colours from the era's tint, the blurred wash behind
// everything, glass surfaces, a cover standing on a glossy floor, and the click wheel itself.

/// The font: Schibsted Grotesk (bold for the menu rows).
func pocketFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .skin(PocketSkin.skin, size: size, weight: weight)
}

/// One accent (the era's tint, lifted so it reads on dark) and tinted near-black darks.
struct PocketPalette {
    let accent: Color
    let ink: Color
    let dim: Color
    let night: Color

    init(_ era: SkinEraArt) {
        // Fallback tint is AftërLyfe's #a9cfe8.
        let t = era.tint ?? RGBColor(r: 0.66, g: 0.81, b: 0.91)
        accent = Color(CoverColorMath.readableAccent(t, fallback: RGBColor(r: 0.66, g: 0.81, b: 0.91)))
        ink = Color(red: 0.90 + 0.07 * t.r, green: 0.90 + 0.07 * t.g, blue: 0.90 + 0.07 * t.b)
        dim = Color(red: 0.90 + 0.07 * t.r, green: 0.90 + 0.07 * t.g, blue: 0.90 + 0.07 * t.b).opacity(0.7)
        night = Color(red: 0.02 + 0.07 * t.r, green: 0.03 + 0.07 * t.g, blue: 0.04 + 0.07 * t.b)
    }
}

// MARK: ground

/// The ground: the cover enlarged, blurred and darkened. Still (Saver, Low Power Mode): a plain dark tint,
/// no blur. Saver: pure black.
struct PocketWash: View {
    let era: SkinEraArt
    let palette: PocketPalette
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                palette.night
                if !still {
                    GeometryReader { geo in
                        SkinStillCover(era: era, contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(1.4)
                            .blur(radius: 36)
                            .clipped()
                    }
                    .fxMarker(.blur)
                    LinearGradient(colors: [palette.night.opacity(0.35), palette.night.opacity(0.8)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: glass

extension View {
    /// Dark tinted glass with a bright top edge; a solid dark panel when still.
    func pocketGlass(_ p: PocketPalette, corner: CGFloat, glow: Bool = false) -> some View {
        modifier(PocketGlassSurface(palette: p, corner: corner, glow: glow))
    }
}

private struct PocketGlassSurface: ViewModifier {
    let palette: PocketPalette
    let corner: CGFloat
    let glow: Bool
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                if still {
                    shape.fill(Color(white: 0.13))
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(glow ? palette.accent.opacity(0.22) : palette.night.opacity(0.4)))
                        .fxMarker(.blur)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.10), .white.opacity(0.22)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
    }
}

// MARK: a cover on a glossy floor

/// A square cover (aspect kept, cropped to a square) with its mirror image fading out under it, about
/// a fifth of its height. Under Saver the reflection is dropped.
struct PocketCoverTile: View {
    let era: SkinEraArt
    let side: CGFloat
    var reflect: Bool = true
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        VStack(spacing: 0) {
            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                .frame(width: side, height: side)
                .clipped()
            if reflect && !saverLook {
                SkinArtView(era: era, slot: .cover, contentMode: .fill)
                    .frame(width: side, height: side)
                    .scaleEffect(x: 1, y: -1)
                    .frame(width: side, height: side * 0.2, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: the wheel

/// One mark on the wheel: Menu, previous, next or play/pause.
struct PocketMark {
    let label: String
    var id: String? = nil
    let action: () -> Void
}

/// The glass click wheel: a ring (300 pt across at full size) with a hub, marks at the compass points and
/// optional rim ticks. Turning a thumb around the ring calls `onSpin` with +1 or -1 per step (with a soft
/// haptic tick). The marks and the hub are separate buttons above the ring, so taps on them never turn it.
/// `inner` is drawn between hub and ring (Now Playing puts the song-shape bar there); `hub` is the hub's picture.
struct PocketWheel<Inner: View, Hub: View>: View {
    let palette: PocketPalette
    var size: CGFloat = 300
    var ticks: Int = 0
    var lit: Int = 0
    /// Half the angle the ticks spread over (72 suits a peeking wheel, 165 a whole one).
    var tickArc: Double = 72
    var menu: PocketMark? = nil
    var previous: PocketMark? = nil
    var next: PocketMark? = nil
    var playPause: (mark: PocketMark, isPlaying: Bool)? = nil
    var hubAction: PocketMark? = nil
    var onSpin: (Int) -> Void = { _ in }
    @ViewBuilder let inner: () -> Inner
    @ViewBuilder let hub: () -> Hub

    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @Environment(\.skinThumbnail) private var thumbnail
    @State private var lastAngle: Double?
    @State private var carry: Double = 0

    /// Degrees of thumb travel around the ring for one step.
    private let stepDegrees = 24.0

    var body: some View {
        let k = size / 300
        let band = 70 * k
        ZStack {
            glassRing(k: k, band: band)
            if ticks > 0 { rimTicks(k: k) }
            // The area that listens for the turning thumb. Everything above it takes its own taps.
            Circle().fill(Color.white.opacity(0.001))
                .gesture(turn)
            inner()
                .frame(width: 160 * k, height: 160 * k)
            hubDisc(k: k)
            marks(k: k)
        }
        .frame(width: size, height: size)
    }

    // MARK: looks

    private func glassRing(k: CGFloat, band: CGFloat) -> some View {
        ZStack {
            if still {
                Circle().strokeBorder(Color(white: saverLook ? 0.10 : 0.14), lineWidth: band)
            } else {
                Circle().strokeBorder(.ultraThinMaterial, lineWidth: band).fxMarker(.blur)
                Circle().strokeBorder(palette.accent.opacity(0.12), lineWidth: band)
            }
            // Bright rim on the top edge, soft dark inner edge.
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1.5)
            Circle().inset(by: band).strokeBorder(Color.black.opacity(0.35), lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The tick ring on the rim: one tick per item, spread `tickArc` degrees to each side of the top, the current
    /// one longer and in the accent. A still drawing: nothing in it moves by itself.
    private func rimTicks(k: CGFloat) -> some View {
        let count = min(ticks, 40)
        let on = ticks > 40 ? Int(Double(lit) / Double(ticks) * Double(count)) : lit
        return Canvas { ctx, canvasSize in
            let c = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            for i in 0..<count {
                let degrees = count == 1 ? 0 : -tickArc + 2 * tickArc * Double(i) / Double(count - 1)
                let a = (degrees - 90) * .pi / 180
                let isOn = i == on
                let r1 = (isOn ? 128.0 : 136.0) * k, r2 = 146.0 * k
                var path = Path()
                path.move(to: CGPoint(x: c.x + CGFloat(cos(a)) * r1, y: c.y + CGFloat(sin(a)) * r1))
                path.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * r2, y: c.y + CGFloat(sin(a)) * r2))
                // A soft light round the lit tick (a wider faint line, no blur), left out when still.
                if isOn && !still {
                    ctx.stroke(path, with: .color(palette.accent.opacity(0.3)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                }
                ctx.stroke(path, with: .color(isOn ? palette.accent : .white.opacity(0.5)),
                           style: StrokeStyle(lineWidth: isOn ? 2.6 : 1.6, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func hubDisc(k: CGFloat) -> some View {
        let d = 116 * k
        let disc = ZStack {
            if still {
                Circle().fill(Color(white: saverLook ? 0.12 : 0.17))
            } else {
                Circle().fill(.ultraThinMaterial).fxMarker(.blur)
                Circle().fill(palette.accent.opacity(0.18))
            }
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.15)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            hub().frame(width: 84 * k, height: 84 * k).clipped()
        }
        .frame(width: d, height: d)
        return Group {
            if let a = hubAction {
                Button(action: a.action) { disc.contentShape(Circle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(a.label)
                    .modifier(SkinOptionalID(id: a.id))
            } else {
                disc.allowsHitTesting(false)
            }
        }
    }

    // MARK: marks

    private func marks(k: CGFloat) -> some View {
        let r = 115 * k
        return ZStack {
            if let m = menu {
                Button(action: m.action) {
                    Text("Menu").font(pocketFont(14, .bold)).foregroundStyle(.white)
                        .frame(width: 64, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(m.label).modifier(SkinOptionalID(id: m.id))
                .offset(y: -r)
            } else {
                // Peeking wheels still name the top mark, as the old players did.
                Text("Menu").font(pocketFont(14, .bold)).foregroundStyle(.white.opacity(0.9))
                    .offset(y: -r).accessibilityHidden(true)
            }
            if let m = previous { markButton("backward.end.fill", m).offset(x: -r) }
            if let m = next { markButton("forward.end.fill", m).offset(x: r) }
            if let p = playPause {
                markButton(p.isPlaying ? "pause.fill" : "play.fill", p.mark).offset(y: r)
            }
        }
    }

    private func markButton(_ symbol: String, _ m: PocketMark) -> some View {
        Button(action: m.action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.label)
        .modifier(SkinOptionalID(id: m.id))
    }

    // MARK: turning

    /// Works out the angle of the thumb around the centre and calls onSpin once per `stepDegrees` of travel.
    private var turn: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                guard !thumbnail else { return }
                let c = size / 2
                let angle = atan2(Double(v.location.y - c), Double(v.location.x - c)) * 180 / .pi
                if let last = lastAngle {
                    var d = angle - last
                    if d > 180 { d -= 360 }
                    if d < -180 { d += 360 }
                    carry += d
                    while abs(carry) >= stepDegrees {
                        let dir = carry > 0 ? 1 : -1
                        carry -= Double(dir) * stepDegrees
                        UISelectionFeedbackGenerator().selectionChanged()
                        onSpin(dir)
                    }
                }
                lastAngle = angle
            }
            .onEnded { _ in
                lastAngle = nil
                carry = 0
            }
    }
}
