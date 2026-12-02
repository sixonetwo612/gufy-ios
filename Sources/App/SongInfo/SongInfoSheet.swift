import SwiftUI

// Song info: tempo, key, an energy chart with the sections and singing marked, and where the
// intro ends and the outro starts. Tap the chart to jump there. Opened from Now Playing ("info.circle").
struct SongInfoSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var info: SongInfoModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch info.status {
                    case .ready(let map):
                        content(map)
                    case .idle, .loading:
                        VStack(spacing: 12) {
                            ProgressView().tint(Velvet.Color.text)
                            statusText("Looking up this song…")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    case .waiting:
                        VStack(spacing: 12) {
                            ProgressView().tint(Velvet.Color.text)
                            statusText("Your Gufy server is working this song out…")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    case .unavailable(let text):
                        statusText(text)
                            .padding(.top, 60)
                            .padding(.horizontal, 12)
                    }
                }
                .padding(16)
            }
            .velvetBackground(nil)
            .navigationTitle("Song info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(Velvet.Font.semibold(16, relativeTo: .body))
                        .foregroundStyle(Velvet.Color.text)
                        .accessibilityIdentifier("songInfoDone")
                }
            }
        }
        .accessibilityIdentifier("songInfoSheet")
        // Loads when the sheet opens and again when the song changes while it is open.
        .task(id: player.currentTrack?.key) {
            await info.load(player.currentSong)
        }
    }

    // MARK: pieces

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(15, relativeTo: .subheadline))
            .foregroundColor(Velvet.Color.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("songInfoStatus")
    }

    @ViewBuilder
    private func content(_ map: SongMap) -> some View {
        HStack(spacing: 12) {
            tile(title: "Tempo", value: map.bpmText ?? "—",
                 sub: map.tempo == nil ? nil : (map.isSteady ? "Steady" : "Loose"),
                 id: "songInfoTempo")
            tile(title: "Key", value: keyName(map) ?? "—", sub: map.key == nil ? nil : keyCode(map),
                 id: "songInfoKey")
        }
        if let energy = map.energy, !energy.isEmpty, map.duration > 0 {
            chartCard(map, energy: energy)
        }
        rows(map)
        statusText("Worked out by your Gufy server")
            .font(Velvet.Font.medium(12, relativeTo: .caption))
    }

    // "A minor" and "8A" from the map's key text ("A minor · 8A", or just "13A").
    private func keyName(_ map: SongMap) -> String? {
        guard let text = map.keyText else { return nil }
        if let dot = text.range(of: " · ") { return String(text[..<dot.lowerBound]) }
        return text
    }

    private func keyCode(_ map: SongMap) -> String? {
        guard let text = map.keyText, let dot = text.range(of: " · ") else { return nil }
        return String(text[dot.upperBound...])
    }

    private func tile(title: String, value: String, sub: String?, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(Velvet.Font.caps)
                .foregroundColor(Velvet.Color.faint)
            Text(value)
                .font(Velvet.Font.bold(24, relativeTo: .title2))
                .foregroundColor(Velvet.Color.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(sub ?? " ")
                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sub.map { "\(title), \(value), \($0)" } ?? "\(title), \(value)")
        .accessibilityIdentifier(id)
    }

    private func rows(_ map: SongMap) -> some View {
        VStack(spacing: 0) {
            if let end = map.introEnd {
                row("Intro ends", Self.time(end))
            }
            if let start = map.outroStart {
                row("Outro starts", Self.time(start))
            }
            if let sections = map.sections, !sections.isEmpty {
                row("Sections", "\(sections.count)")
            }
        }
        .velvetCard()
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
                .font(Velvet.Font.medium(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
            Spacer()
            Text(value)
                .font(Velvet.Font.semibold(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.muted)
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    static func time(_ seconds: Double) -> String {
        let whole = max(Int(seconds.rounded()), 0)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    // MARK: chart

    private func chartCard(_ map: SongMap, energy: [Double]) -> some View {
        let sectionCount = map.sections?.count ?? 0
        return EnergyChart(map: map, energy: energy,
                           position: { player.elapsed() },
                           seek: { player.seek(to: $0) })
            .frame(height: 134)
            .padding(12)
            .velvetCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sectionCount > 0 ? "Energy chart, \(sectionCount) sections" : "Energy chart")
            .accessibilityHint("Tap to jump to that part of the song")
            .accessibilityIdentifier("songInfoChart")
    }
}

// The bars, section marks, singing band and playhead. Tap or drag to seek.
private struct EnergyChart: View {
    let map: SongMap
    let energy: [Double]
    let position: () -> Double
    let seek: (Double) -> Void

    // While a finger is down the playhead follows it.
    @State private var dragFraction: Double?

    private let barsHeight: CGFloat = 120
    private let bandHeight: CGFloat = 6

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    draw(context, size)
                }
                // Only while the sheet is on screen: the playhead moves twice a second.
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    let fraction = dragFraction ?? clamp(position() / map.duration)
                    Rectangle()
                        .fill(Velvet.Color.text)
                        .frame(width: 2, height: barsHeight + 4 + bandHeight)
                        .offset(x: max(fraction * box.size.width - 1, 0))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragFraction = clamp(value.location.x / max(box.size.width, 1))
                    }
                    .onEnded { value in
                        let fraction = clamp(value.location.x / max(box.size.width, 1))
                        dragFraction = nil
                        seek(fraction * map.duration)
                    }
            )
        }
    }

    private func clamp(_ value: Double) -> Double {
        return min(max(value, 0), 1)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let width = size.width
        let duration = map.duration
        let count = energy.count
        let slot = width / CGFloat(count)
        let barWidth = max(slot * 0.7, 1)

        // The bars.
        for (index, value) in energy.enumerated() {
            let height = max(CGFloat(clamp(value)) * barsHeight, 2)
            let rect = CGRect(x: CGFloat(index) * slot + (slot - barWidth) / 2,
                              y: barsHeight - height, width: barWidth, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: min(barWidth / 2, 2)),
                         with: .color(Velvet.Color.primary))
        }

        // The intro and outro are dimmed.
        let dim = GraphicsContext.Shading.color(Velvet.Color.ink.opacity(0.55))
        if let end = map.introEnd, end > 0 {
            let x = CGFloat(clamp(end / duration)) * width
            context.fill(Path(CGRect(x: 0, y: 0, width: x, height: barsHeight)), with: dim)
        }
        if let start = map.outroStart, start < duration {
            let x = CGFloat(clamp(start / duration)) * width
            context.fill(Path(CGRect(x: x, y: 0, width: width - x, height: barsHeight)), with: dim)
        }

        // Thin marks where a section starts.
        for start in map.sections ?? [] where start > 0 && start < duration {
            let x = CGFloat(start / duration) * width
            context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: barsHeight)),
                         with: .color(Velvet.Color.text.opacity(0.45)))
        }

        // The singing band under the bars.
        let bandY = barsHeight + 4
        context.fill(Path(roundedRect: CGRect(x: 0, y: bandY, width: width, height: bandHeight), cornerRadius: 3),
                     with: .color(Velvet.Color.cardRaised))
        for stretch in map.singing ?? [] where stretch.count >= 2 {
            let from = CGFloat(clamp(stretch[0] / duration)) * width
            let to = CGFloat(clamp(stretch[1] / duration)) * width
            if to > from {
                context.fill(Path(roundedRect: CGRect(x: from, y: bandY, width: to - from, height: bandHeight), cornerRadius: 3),
                             with: .color(Velvet.Color.text.opacity(0.85)))
            }
        }
    }
}
