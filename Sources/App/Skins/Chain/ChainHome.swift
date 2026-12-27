import SwiftUI

// Chain: Home. Each era hangs as its pendant under a hairline, with its logo below.
// Three to a row, every other chain a little lower. The playing era is fully lit, the rest a touch dimmer.
struct ChainHomeView: View {
    let model: HomeScreenModel
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @State private var rowsMemo = Memo<UUID, [[HomeEra]]>()

    private let columns = 3

    // The eras with a pendant come first (the library holds thousands of covers), then the rest.
    private var rows: [[HomeEra]] {
        rowsMemo.value(for: model.erasID) {
            let eras = ChainOrder.pendantsFirst(model.eras)
            return stride(from: 0, to: eras.count, by: columns).map { Array(eras[$0..<min($0 + columns, eras.count)]) }
        }
    }

    var body: some View {
        let accent = ChainStyle.accent(model.playing ?? model.eras.first?.era ?? .sample)
        ZStack {
            background
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    LazyVStack(spacing: 20) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            VStack(spacing: 0) {
                                ChainHairline(opacity: 0.28)
                                HStack(alignment: .top, spacing: 8) {
                                    ForEach(Array(row.enumerated()), id: \.element.id) { col, item in
                                        ChainHomeItem(item: item, accent: accent) { model.openAlbum(item.id) }
                                            .padding(.top, col % 2 == 1 ? 20 : 0)
                                    }
                                    // keep a short last row aligned to the same columns
                                    ForEach(0..<(columns - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                }
            }
        }
        // The skin's own chrome: a mini-player (only while something plays) and the Home / Library / Search row,
        // on a flat dark bar with a hairline above it.
        .safeAreaInset(edge: .bottom, spacing: 0) { dock(accent: accent) }
    }

    private func dock(accent: Color) -> some View {
        VStack(spacing: 0) {
            ChainHairline(opacity: 0.28)
            if let era = model.playing, let song = model.playingSong {
                HStack(spacing: 12) {
                    SkinHomeMiniOpen(model: model) {
                        HStack(spacing: 12) {
                            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title).font(ChainStyle.font(15, .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(era.albumTitle).font(ChainStyle.font(12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                        }
                    }
                    SkinHomePlayPause(model: model, color: accent)
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
            SkinHomeTabRow(model: model, font: ChainStyle.font(11), on: accent, off: .white.opacity(0.7))
                .padding(.horizontal, 16).padding(.bottom, 2)
        }
        .background(saverLook ? Color.black : ChainStyle.ground)
    }

    private var background: some View {
        ZStack {
            (saverLook ? Color.black : ChainStyle.ground)
            // The blurred cover only when not still (Saver, Low Power Mode): then it is the flat ground.
            if !still, !saverLook, let era = model.playing ?? model.eras.first?.era {
                SkinBlurredCover(era: era, darken: 0.3).fxMarker(.blur)
            }
            if !saverLook { Color(red: 7 / 255, green: 14 / 255, blue: 24 / 255).opacity(0.7) }
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        let accent = ChainStyle.accent(model.playing ?? model.eras.first?.era ?? .sample)
        return HStack(spacing: 12) {
            title
            Spacer(minLength: 0)
            SkinShelfButton(model: model) { doorIcon("cube", accent: accent) }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles", accent: accent) }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
    }

    private func doorIcon(_ symbol: String, accent: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(accent)
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(accent.opacity(0.7), lineWidth: 1.5))
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.artistName)
                .font(ChainStyle.font(28, .semibold, relativeTo: .title))
                .tracking(-0.4)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(SkinText.albumFacts(songs: model.totalSongs, totalSeconds: 0))
                .font(ChainStyle.font(13))
                .foregroundStyle(.white.opacity(0.72))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The order of the Chain home strip.
enum ChainOrder {
    /// Eras that have a pendant first, the others after them; each group keeps its incoming order.
    static func pendantsFirst(_ eras: [HomeEra]) -> [HomeEra] {
        let with = eras.filter { $0.era.source(.pendant) == .pendant }
        let without = eras.filter { $0.era.source(.pendant) != .pendant }
        return with + without
    }
}

/// One hanging era: a short thread, the pendant, the logo, and a line of facts.
private struct ChainHomeItem: View {
    let item: HomeEra
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.28)).frame(width: 1, height: 8)
                ChainPendantArt(era: item.era, height: 176)
                    .frame(maxWidth: .infinity, minHeight: 176, maxHeight: 176, alignment: .top)
                    .brightness(item.isPlaying ? 0 : -0.15)
                SkinArtView(era: item.era, slot: .logo, skin: .chain, titleSize: 15)
                    .frame(maxWidth: 90)
                    .frame(height: 26)
                    .padding(.top, 8)
                Text(facts)
                    .font(ChainStyle.font(11).monospacedDigit())
                    .foregroundStyle(item.isPlaying ? accent : .white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minHeight: 16)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("skinEra.\(item.id)")
    }

    private var facts: String {
        if item.isPlaying { return "Playing now" }
        return item.songCount == 1 ? "1 song" : "\(item.songCount) songs"
    }

    private var label: String {
        var parts = [item.era.title.isEmpty ? item.era.albumTitle : item.era.title]
        parts.append(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")
        if let y = item.year { parts.append(String(y)) }
        if item.isPlaying { parts.append("playing") }
        return parts.joined(separator: ", ")
    }
}
