import SwiftUI

// A round 24-hour clock: each hour is a bar pointing outwards from the centre,
// as long as that hour's plays compared with the busiest hour. 0 is at the top.
struct ListeningClockView: View {
    let grid: [[Int]]

    private var totals: [Int] { ListeningClock.hourTotals(grid) }

    private func hourText(_ hour: Int) -> String { String(format: "%02d:00", hour) }

    private var accessibilityValue: String {
        let totals = totals
        return ListeningClock.topHours(totals, count: 3)
            .map { "\(hourText($0)), \(totals[$0]) \(totals[$0] == 1 ? "play" : "plays")" }
            .joined(separator: "; ")
    }

    var body: some View {
        let totals = totals
        if let busiest = ListeningClock.busiestHour(totals) {
            VStack(spacing: 12) {
                ClockFace(totals: totals, peak: totals[busiest])
                    .frame(height: 240)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Listening clock")
                    .accessibilityValue(accessibilityValue)
                Text("You listen most around \(hourText(busiest))")
                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .velvetCard()
            .accessibilityIdentifier("statsListeningClock")
        }
    }
}

private struct ClockFace: View {
    let totals: [Int]
    let peak: Int

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let labelRadius = size / 2 - 8
            let inner = size * 0.14
            let maxBar = labelRadius - 14 - inner
            ZStack {
                Circle()
                    .stroke(Velvet.Color.faint.opacity(0.4), lineWidth: 1)
                    .frame(width: (inner + maxBar) * 2, height: (inner + maxBar) * 2)
                ForEach(0..<24, id: \.self) { hour in
                    let fraction = peak > 0 ? Double(totals[hour]) / Double(peak) : 0
                    let length = max(fraction > 0 ? 3 : 0, maxBar * fraction)
                    // Angle in degrees: hour 0 at the top, going clockwise.
                    let angle = Double(hour) / 24 * 360
                    Capsule()
                        .fill(Velvet.Color.primary.opacity(fraction > 0 ? 0.35 + 0.65 * fraction : 0))
                        .frame(width: 8, height: length)
                        .offset(y: -(inner + length / 2))
                        .rotationEffect(.degrees(angle))
                        .position(center)
                }
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    let radians = Double(hour) / 24 * 2 * Double.pi
                    Text("\(hour)")
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .position(x: center.x + CGFloat(sin(radians)) * labelRadius,
                                  y: center.y - CGFloat(cos(radians)) * labelRadius)
                }
            }
        }
    }
}
