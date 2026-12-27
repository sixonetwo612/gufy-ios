import SwiftUI
import UIKit

// Contact sheet: shared parts. Every cover of the era laid out like a photo contact sheet: numbered frames,
// a ruled film edge, and the cover in use circled with a grease pencil. No blur or motion except the blurred
// ground, which is left out when still. Mockups: gufy_ios-next docs/design/round3/6-contact.

/// Sizes and spacing of the look in one place (4 / 8 scale).
enum ContactToken {
    static let margin: CGFloat = 16
    static let gap: CGFloat = 4
    static let homeGap: CGFloat = 3
    static let sizeTitle: CGFloat = 28
    static let sizeRow: CGFloat = 17
    static let sizeBody: CGFloat = 14
    static let sizeSmall: CGFloat = 12
    static let sizeMark: CGFloat = 11   // frame numbers and the film edge, monospaced
}

enum ContactStyle {
    static let look = LookSkin.contactSheet
    /// Warm off-white ink, never pure white.
    static let ink = Color(red: 0.965, green: 0.945, blue: 0.905)
    /// The grease-pencil yellow-orange used when the era's colour is unknown.
    private static let pencil = RGBColor(r: 0.98, g: 0.72, b: 0.22)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight)
    }

    /// Frame numbers and film-edge text: Inter Tight digits, tabular, wide-tracked.
    static func mark(_ size: CGFloat = ContactToken.sizeMark) -> Font {
        font(size, .medium).monospacedDigit()
    }

    private static func hsb(_ tint: RGBColor?) -> (h: Double, s: Double) {
        let t = tint ?? pencil
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s))
    }

    /// The sharp accent: the era's colour brought up to a bright, clear tone.
    static func accent(_ tint: RGBColor?) -> Color {
        let (h, s) = hsb(tint)
        return Color(hue: h, saturation: min(0.85, max(0.55, s)), brightness: 1)
    }

    /// The ground: the era's colour taken down to near black.
    static func dark(_ tint: RGBColor?, level: Double = 0.08) -> Color {
        let (h, s) = hsb(tint)
        return Color(hue: h, saturation: min(0.55, s * 0.7), brightness: level)
    }
}

// MARK: the remembered pick

/// Which of an era's covers the owner circled. Remembered on the phone per era title; only this look reads it
/// (it does not reach the lock screen, widgets or CarPlay: that needs an app-wide "chosen cover" field).
final class ContactPicks: ObservableObject {
    static let shared = ContactPicks()
    private static let key = "contact.picks"
    @Published private var picks: [String: String]

    private init() {
        picks = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
    }

    func pick(for era: SkinEraArt) -> String { picks[era.albumTitle.lowercased()] ?? "main" }

    func set(_ id: String, for era: SkinEraArt) {
        picks[era.albumTitle.lowercased()] = id
        UserDefaults.standard.set(picks, forKey: Self.key)
    }
}

extension SkinEraArt {
    /// Every picture this era can wear: the cover, the era picture, the alternate covers (no owner pictures:
    /// Now Playing has no access to them).
    var contactCovers: [SkinBookletCover] { SkinModelFactory.bookletCovers(art: art, own: []) }
}

/// The cover in use: the picked one when it is still in the list, else the first.
func contactChosenIndex(_ covers: [SkinBookletCover], pick: String) -> Int {
    covers.firstIndex { $0.id == pick } ?? 0
}

// MARK: a picture

/// One cover picture, always square and cropped (never stretched). Falls back to the library cover.
struct ContactPicture: View {
    let era: SkinEraArt
    let picture: SkinBookletCover.Picture
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { inner }
            .clipped()
    }

    @ViewBuilder private var inner: some View {
        switch picture {
        case .main:
            SkinArtView(era: era, slot: .cover, contentMode: .fill)
        case .art(let asset):
            ArtAssetView(asset: asset, source: thumbnail ? SkinStillsOnlySource.shared : ArtStore.shared,
                         contentMode: .fill) {
                SkinStillCover(era: era, contentMode: .fill)
            }
        case .file(let url):
            ContactFilePicture(url: url, era: era)
        }
    }
}

/// One of the owner's own pictures, loaded off the main thread; the library cover while it loads.
private struct ContactFilePicture: View {
    let url: URL
    let era: SkinEraArt
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            SkinStillCover(era: era, contentMode: .fill)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: url) {
            let file = url
            image = await Task.detached(priority: .utility) { AltCoverStore.loadImage(at: file, maxPixel: 900) }.value
        }
    }
}

/// An empty frame of film: nothing was shot here.
struct ContactBlankFrame: View {
    let tint: RGBColor?
    var body: some View {
        Rectangle()
            .fill(ContactStyle.dark(tint, level: 0.15))
            .overlay(Rectangle().strokeBorder(.white.opacity(0.1), lineWidth: 1))
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

// MARK: ground

/// The page ground: the picked cover enlarged, blurred and darkened, under a dark veil. Pure black when the
/// Saver is on, and a plain dark colour (no blur) when still.
struct ContactGround: View {
    let era: SkinEraArt
    let picture: SkinBookletCover.Picture
    @Environment(\.saverLook) private var saverLook
    @Environment(\.stillLook) private var still

    var body: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                ContactStyle.dark(era.tint, level: 0.1)
                if StillRule.mayBlur(still: still) {
                    // the square picture is made big enough to cover the whole screen
                    GeometryReader { geo in
                        let big = max(geo.size.width, geo.size.height) * 1.3
                        ContactPicture(era: era, picture: picture)
                            .frame(width: big, height: big)
                            .blur(radius: 44)
                            .overlay(Color.black.opacity(0.42))
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .clipped()
                    .fxMarker(.blur)
                }
                LinearGradient(colors: [.clear, ContactStyle.dark(era.tint, level: 0.07).opacity(0.9)],
                               startPoint: .center, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: the grease-pencil pick

/// A hand-drawn loop round a frame: slightly wobbly, a little wider than it is tall, and it overshoots
/// its own start the way a pencil does.
struct ContactPencilRing: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let cx = Double(rect.midX), cy = Double(rect.midY)
        let a = Double(rect.width) / 2, b = Double(rect.height) / 2
        let steps = 96
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let ang = -Double.pi * 0.8 + t * 2 * Double.pi * 1.07
            let c = cos(ang), s = sin(ang)
            // a rounded square rather than an ellipse
            let x = (c < 0 ? -1.0 : 1.0) * pow(abs(c), 0.5)
            let y = (s < 0 ? -1.0 : 1.0) * pow(abs(s), 0.5)
            let wobble = 1 + 0.006 * sin(t * 2 * .pi * 6 + 1.3) + 0.014 * t - 0.007
            let point = CGPoint(x: cx + a * wobble * x, y: cy + b * wobble * y)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        return p
    }
}

extension View {
    /// Circles a frame with the grease pencil.
    func contactPencil(_ on: Bool, accent: Color, outset: CGFloat = 3) -> some View {
        overlay {
            if on {
                ContactPencilRing()
                    .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .rotationEffect(.degrees(-1.5))
                    .padding(-outset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: the film edge

/// A ruled strip with ticks and a small label: the edge of the sheet.
struct ContactFilmEdge: View {
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(ContactStyle.mark()).tracking(1.4)
                .foregroundStyle(ContactStyle.ink.opacity(0.78))
                .lineLimit(1)
            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: 0, y: size.height - 0.5))
                line.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                context.stroke(line, with: .color(.white.opacity(0.35)), lineWidth: 1)
                var x: CGFloat = 0
                var n = 0
                while x <= size.width {
                    let tall = n % 5 == 0
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: size.height))
                    tick.addLine(to: CGPoint(x: x, y: size.height - (tall ? 8 : 4)))
                    context.stroke(tick, with: .color(.white.opacity(tall ? 0.5 : 0.3)), lineWidth: 1)
                    x += 6; n += 1
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

// MARK: the sheet (album page)

/// All the era's covers as one contact sheet: the picked one large and circled, two beside it, the rest in rows
/// of four, blank film where a row is short. Tap a frame to circle it instead.
struct ContactSheetGrid: View {
    let era: SkinEraArt
    let covers: [SkinBookletCover]
    let chosen: Int
    let width: CGFloat
    let pick: (String) -> Void

    private let gap = ContactToken.gap

    var body: some View {
        let accent = ContactStyle.accent(era.tint)
        let others = covers.indices.filter { $0 != chosen }
        let large = (width - gap) * 0.66
        let side = width - gap - large
        let small = (width - gap * 3) / 4
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: gap) {
                VStack(alignment: .leading, spacing: 4) {
                    if covers.indices.contains(chosen) {
                        tile(chosen, size: large, accent: accent, on: true)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(covers.indices.contains(chosen) ? covers[chosen].caption : era.albumTitle)
                            .font(ContactStyle.font(ContactToken.sizeRow, .semibold)).lineLimit(1)
                        Text("On the cover")
                            .font(ContactStyle.font(ContactToken.sizeBody)).foregroundStyle(ContactStyle.ink.opacity(0.78))
                    }
                    .frame(height: 40, alignment: .top)
                }
                .frame(width: large)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(0..<2, id: \.self) { slot in
                        if slot < others.count {
                            tile(others[slot], size: side, accent: accent, on: false)
                        } else {
                            ContactBlankFrame(tint: era.tint).frame(width: side, height: side)
                        }
                    }
                }
                .frame(width: side)
            }
            let rest = Array(others.dropFirst(2))
            ForEach(Array(stride(from: 0, to: rest.count, by: 4)), id: \.self) { start in
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<4, id: \.self) { col in
                        if start + col < rest.count {
                            tile(rest[start + col], size: small, accent: accent, on: false)
                        } else {
                            ContactBlankFrame(tint: era.tint).frame(width: small, height: small)
                        }
                    }
                }
            }
        }
    }

    /// One numbered frame with its caption under it (the large one has its caption drawn by the grid).
    private func tile(_ index: Int, size: CGFloat, accent: Color, on: Bool) -> some View {
        let cover = covers[index]
        return Button { pick(cover.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                ContactPicture(era: era, picture: cover.picture)
                    .frame(width: size, height: size)
                    .overlay(alignment: .topLeading) { number(index) }
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(accent))
                                .padding(8)
                        }
                    }
                    .contactPencil(on, accent: accent)
                if !on {
                    Text(cover.caption)
                        .font(ContactStyle.font(ContactToken.sizeSmall)).foregroundStyle(ContactStyle.ink.opacity(0.78))
                        .lineLimit(1).frame(width: size, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(cover.caption), frame \(index + 1) of \(covers.count)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("contactFrame.\(index)")
    }

    /// The frame number printed on the film, on a small dark chip so it reads on any picture.
    private func number(_ index: Int) -> some View {
        Text("\(index + 1)")
            .font(ContactStyle.mark()).foregroundStyle(ContactStyle.ink)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Rectangle().fill(.black.opacity(0.55)))
            .accessibilityHidden(true)
    }
}

// MARK: the strip (Now Playing)

/// Up to seven small frames in a row, the one in use circled; "6 of 7" and its name sit on the left.
struct ContactFrameStrip: View {
    let era: SkinEraArt
    let covers: [SkinBookletCover]
    let chosen: Int
    let pick: (String) -> Void

    var body: some View {
        let accent = ContactStyle.accent(era.tint)
        let first = max(0, min(chosen - 3, covers.count - 7))
        let shown = Array(first..<min(covers.count, first + 7))
        // The name sits above the frames: seven 44 pt targets leave no room beside them.
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(covers.indices.contains(chosen) ? covers[chosen].caption : era.albumTitle)
                    .font(ContactStyle.font(ContactToken.sizeBody, .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text("Frame \(chosen + 1) of \(covers.count)")
                    .font(ContactStyle.mark(ContactToken.sizeSmall)).foregroundStyle(ContactStyle.ink.opacity(0.78))
            }
            HStack(spacing: 0) {
                ForEach(shown, id: \.self) { i in
                    Button { pick(covers[i].id) } label: {
                        ContactPicture(era: era, picture: covers[i].picture)
                            .frame(width: 30, height: 30)
                            .contactPencil(i == chosen, accent: accent, outset: 3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(covers[i].caption), frame \(i + 1) of \(covers.count)")
                    .accessibilityAddTraits(i == chosen ? .isSelected : [])
                    .accessibilityIdentifier("contactStrip.\(i)")
                }
            }
            .padding(.leading, -7)   // the first picture lines up with the name
        }
    }
}
