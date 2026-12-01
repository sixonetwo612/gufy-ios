import SwiftUI
import Charts

// The same data as a 3D scatter you can spin with a finger. iOS 26 and later.
@available(iOS 26, *)
struct StatsChart3D: View {
    let grid: [[Int]]

    private struct Point: Identifiable {
        let day: Int
        let hour: Int
        let plays: Int
        var id: Int { day * 24 + hour }
    }

    private var points: [Point] {
        var result: [Point] = []
        for day in 0..<min(7, grid.count) {
            for hour in 0..<min(24, grid[day].count) where grid[day][hour] > 0 {
                result.append(Point(day: day, hour: hour, plays: grid[day][hour]))
            }
        }
        return result
    }

    var body: some View {
        Chart3D(points) { point in
            PointMark(x: .value("Hour", point.hour),
                      y: .value("Plays", point.plays),
                      z: .value("Day", point.day))
            .foregroundStyle(Velvet.Color.primary)
        }
        .frame(height: 280)
        .padding(14)
        .velvetCard()
        .accessibilityIdentifier("statsChart3D")
    }
}
