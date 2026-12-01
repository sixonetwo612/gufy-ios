import SwiftUI
import Charts

private let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

private struct Cell: Identifiable {
    let day: String
    let hour: String
    let plays: Int
    var id: String { day + hour }
}

// Plays by weekday (rows) and hour (columns) as a heat map. Works on every iOS version.
struct StatsHeatmap: View {
    let grid: [[Int]]

    private var cells: [Cell] {
        var result: [Cell] = []
        for day in 0..<min(7, grid.count) {
            for hour in 0..<min(24, grid[day].count) {
                result.append(Cell(day: weekdayNames[day], hour: String(format: "%02d", hour), plays: grid[day][hour]))
            }
        }
        return result
    }

    var body: some View {
        let top = max(1, grid.flatMap { $0 }.max() ?? 1)
        Chart(cells) { cell in
            RectangleMark(x: .value("Hour", cell.hour), y: .value("Day", cell.day),
                          width: .ratio(0.9), height: .ratio(0.9))
                .foregroundStyle(cell.plays == 0 ? Color.white.opacity(0.05)
                                 : Velvet.Color.primary.opacity(0.25 + 0.75 * Double(cell.plays) / Double(top)))
        }
        .chartXAxis {
            AxisMarks(values: .automatic) { value in
                if let hour = value.as(String.self), ["00", "06", "12", "18"].contains(hour) {
                    AxisValueLabel().foregroundStyle(Velvet.Color.muted)
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: weekdayNames) { _ in
                AxisValueLabel(centered: true).foregroundStyle(Velvet.Color.muted)
            }
        }
        .chartYScale(domain: weekdayNames)
        .frame(height: 220)
        .padding(14)
        .velvetCard()
        .accessibilityIdentifier("statsHeatmap")
        .accessibilityLabel("Plays by weekday and hour")
    }
}
