import SwiftUI

private let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

// Plays by weekday (rows) and hour (columns) as a heat map. Works on every iOS version.
// Built as plain rows (a label, then 24 cells) so each day name sits exactly beside its row.
struct StatsHeatmap: View {
    let grid: [[Int]]

    private func plays(_ day: Int, _ hour: Int) -> Int {
        guard day < grid.count, hour < grid[day].count else { return 0 }
        return grid[day][hour]
    }

    var body: some View {
        let top = max(1, grid.flatMap { $0 }.max() ?? 1)
        Grid(horizontalSpacing: 2, verticalSpacing: 3) {
            // Hour labels above the columns: 00, 06, 12, 18.
            GridRow {
                Color.clear.frame(width: 34, height: 14)
                ForEach(0..<24, id: \.self) { hour in
                    Color.clear
                        .frame(height: 14)
                        .overlay(alignment: .leading) {
                            if hour % 6 == 0 {
                                Text(String(format: "%02d", hour))
                                    .font(Velvet.Font.medium(10, relativeTo: .caption2))
                                    .foregroundStyle(Velvet.Color.muted)
                                    .fixedSize()
                            }
                        }
                }
            }
            ForEach(0..<7, id: \.self) { day in
                GridRow {
                    Text(weekdayNames[day])
                        .font(Velvet.Font.medium(11, relativeTo: .caption2))
                        .foregroundStyle(Velvet.Color.muted)
                        .frame(width: 34, alignment: .leading)
                    ForEach(0..<24, id: \.self) { hour in
                        let count = plays(day, hour)
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(count == 0 ? Color.white.opacity(0.05)
                                  : Velvet.Color.primary.opacity(0.25 + 0.75 * Double(count) / Double(top)))
                            .frame(height: 24)
                    }
                }
            }
        }
        .padding(14)
        .velvetCard()
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("statsHeatmap")
        .accessibilityLabel("Plays by weekday and hour")
    }
}
