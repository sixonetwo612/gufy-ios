import SwiftUI
import UIKit

// MARK: song shape

enum SkinShapeStyle {
    case bars     // vertical bars along a line (Sandwich, Case)
    case mirror   // bars mirrored up and down from a centre line (Chain)
    case ring     // bars standing out from a circle (Wheel, drawn around the cover)
}

/// The song-shape bar: played part in `accent`, the rest dim. Drag (or, for .ring, drag around the
/// circle) to seek; `onSeek` gets the fraction 0...1 once, when the finger lifts. While dragging the
/// bar shows the dragged position. With `levels` nil it draws an even low line.
/// .ring fills the shorter side of the view and leaves the middle empty for a cover.
struct SkinShapeBar: View {
    let levels: [Double]?
    /// Fraction played, 0...1.
    let progress: Double
    var style: SkinShapeStyle = .bars
    var accent: Color = .white
    var barCount: Int = 64
    var onSeek: (Double) -> Void = { _ in }

    /// The position under the finger while dragging, nil otherwise.
    @State private var dragged: Double?
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        let count = max(1, barCount)
        let bars = SongShape.bars(energy: levels ?? Array(repeating: 0.2, count: count), count: count)
        let shown = min(1, max(0, dragged ?? progress))
        GeometryReader { geo in
            Canvas { context, size in
                draw(context: &context, size: size, bars: bars, shown: shown)
            }
            .contentShape(Rectangle())
            .allowsHitTesting(!thumbnail)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { dragged = fraction(at: $0.location, in: geo.size) }
                    .onEnded { value in
                        let f = fraction(at: value.location, in: geo.size)
                        dragged = nil
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSeek(f)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Song position")
        .accessibilityValue("\(Int(shown * 100)) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(1, progress + 0.05))
            case .decrement: onSeek(max(0, progress - 0.05))
            @unknown default: break
            }
        }
    }

    // MARK: touch to fraction

    private func fraction(at point: CGPoint, in size: CGSize) -> Double {
        switch style {
        case .ring:
            return SkinRing.fraction(dx: Double(point.x - size.width / 2), dy: Double(point.y - size.height / 2))
        case .bars, .mirror:
            return min(1, max(0, Double(point.x / max(1, size.width))))
        }
    }

    // MARK: drawing

    private func draw(context: inout GraphicsContext, size: CGSize, bars: [Double], shown: Double) {
        guard size.width > 0, size.height > 0, !bars.isEmpty else { return }
        let dim = accent.opacity(0.3)
        let count = bars.count
        func colour(_ i: Int) -> Color { Double(i) / Double(count) < shown ? accent : dim }

        switch style {
        case .bars, .mirror:
            let slot = size.width / CGFloat(count)
            let barWidth = max(1.5, slot * 0.62)
            let midY = size.height / 2
            for i in 0..<count {
                let level = CGFloat(min(1, max(0, bars[i])))
                // Full height for .bars; each half for .mirror.
                let h = max(style == .mirror ? 1.5 : 3, size.height * level * (style == .mirror ? 0.5 : 1))
                let x = slot * CGFloat(i) + (slot - barWidth) / 2
                let rect = style == .mirror
                    ? CGRect(x: x, y: midY - h, width: barWidth, height: h * 2)
                    : CGRect(x: x, y: midY - h / 2, width: barWidth, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(colour(i)))
            }
            if dragged != nil {
                let x = size.width * CGFloat(shown)
                context.fill(Path(roundedRect: CGRect(x: x - 1, y: 0, width: 2, height: size.height), cornerRadius: 1),
                             with: .color(.white))
            }
        case .ring:
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = min(size.width, size.height) / 2
            let inner = outer * 0.62
            let lineWidth = max(1.5, 2 * .pi * inner / CGFloat(count) * 0.55)
            let reach = outer - inner - lineWidth / 2
            for i in 0..<count {
                let level = CGFloat(min(1, max(0, bars[i])))
                let length = max(0.1, level) * reach
                let angle = 2 * Double.pi * (Double(i) + 0.5) / Double(count) - Double.pi / 2
                let dir = CGPoint(x: CGFloat(cos(angle)), y: CGFloat(sin(angle)))
                var path = Path()
                path.move(to: CGPoint(x: centre.x + dir.x * (inner + lineWidth / 2), y: centre.y + dir.y * (inner + lineWidth / 2)))
                path.addLine(to: CGPoint(x: centre.x + dir.x * (inner + lineWidth / 2 + length), y: centre.y + dir.y * (inner + lineWidth / 2 + length)))
                context.stroke(path, with: .color(colour(i)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }
            if dragged != nil {
                let angle = 2 * Double.pi * shown - Double.pi / 2
                let dir = CGPoint(x: CGFloat(cos(angle)), y: CGFloat(sin(angle)))
                var head = Path()
                head.move(to: CGPoint(x: centre.x + dir.x * (inner - 4), y: centre.y + dir.y * (inner - 4)))
                head.addLine(to: CGPoint(x: centre.x + dir.x * outer, y: centre.y + dir.y * outer))
                context.stroke(head, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }
}
