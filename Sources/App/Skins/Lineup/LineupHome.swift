import SwiftUI

// Lineup: Home. A festival bill made of nothing but the era name logos: three headliners, then pairs, then
// trios, each with a small year under it. The playing era gets a glow and a small playing mark.
// Years are drawn small under each logo. No animation: the bill never moves.
// The dock at the bottom holds the mini-player and the Home / Library / Search row (the app's own bar is hidden here).
struct LineupHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @State private var linesMemo = Memo<UUID, [Line]>()

    private typealias S = LineupStyle

    private var scene: SkinEraArt { model.playing ?? model.eras.first?.era ?? .sample }

    /// One line of the bill: how many logos and how big.
    private struct Line: Identifiable {
        var id: Int
        var eras: [HomeEra]
        var size: CGSize
    }

    /// 3 headliners (one per line), then pairs, then trios, repeating pairs and trios for the rest.
    private var lines: [Line] { linesMemo.value(for: model.erasID) { makeLines() } }

    private func makeLines() -> [Line] {
        var out: [Line] = []
        var rest = model.eras[...]
        func take(_ n: Int, _ size: CGSize) {
            let chunk = Array(rest.prefix(n))
            rest = rest.dropFirst(n)
            if !chunk.isEmpty { out.append(Line(id: out.count, eras: chunk, size: size)) }
        }
        for _ in 0..<3 { take(1, S.headSize) }
        var pair = true
        while !rest.isEmpty {
            if pair { take(2, S.pairSize) } else { take(3, S.trioSize) }
            pair.toggle()
        }
        return out
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
            .foregroundStyle(S.accent(scene.tint))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {       // only the lines near the screen are built
                Text(model.artistName)
                    .font(S.font(S.title, .bold)).tracking(-0.4)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 100)     // the two buttons sit in the right corner
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        HStack(spacing: 0) {
                            SkinShelfButton(model: model) { doorIcon("cube") }
                            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
                        }
                        .padding(.trailing, 8)
                    }
                    .padding(.top, 8)
                Text("\(model.eras.count) eras, \(S.count(model.totalSongs)) songs")
                    .font(S.font(S.small, .medium)).foregroundStyle(S.dim)
                    .padding(.top, 2).padding(.bottom, 24)
                if model.eras.isEmpty {
                    Text("No eras yet. Add songs and their logos will line up here.")
                        .font(S.font(S.body, .medium)).foregroundStyle(S.dim)
                        .multilineTextAlignment(.center).padding(.horizontal, 32).padding(.top, 24)
                }
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: S.billGap) {
                        ForEach(line.eras) { item in slot(item, size: line.size) }
                    }
                    .padding(.bottom, S.billGap)
                }
                Color.clear.frame(height: 16)
            }
            .padding(.horizontal, S.billInset)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .foregroundStyle(S.ink)
        .background {
            ZStack(alignment: .top) {
                if saverLook {
                    Color.black
                } else {
                    S.dark(scene.tint, level: 0.07)
                    // a faint wash of the era colour at the top
                    LinearGradient(colors: [S.accent(scene.tint).opacity(0.16), S.accent(scene.tint).opacity(0.05), .clear],
                                   startPoint: .top, endPoint: .init(x: 0.5, y: 0.8))
                }
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(!thumbnail)
    }

    // MARK: one logo

    /// The logo (tap opens the album) with its year under it. The playing one has a mark on the left and a glow.
    private func slot(_ item: HomeEra, size: CGSize) -> some View {
        let accent = S.accent(item.era.tint)
        return Button { model.openAlbum(item.id) } label: {
            VStack(spacing: 2) {
                LineupLogo(era: item.era, size: size, titleSize: size.height * 0.45)
                    .background {
                        if item.isPlaying && !saverLook {
                            LineupGlow(color: accent.opacity(0.4), size: CGSize(width: size.width * 1.3, height: size.height * 1.7))
                        }
                    }
                    .overlay(alignment: .leading) {
                        if item.isPlaying {
                            Image(systemName: "waveform").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                                .offset(x: -14)
                        }
                    }
                Text(item.year.map { String($0) } ?? " ")
                    .font(S.font(S.small, .medium).monospacedDigit())
                    .foregroundStyle(item.isPlaying ? accent : S.dim)
                    .frame(height: 16)
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.era.albumTitle)\(item.year.map { ", \($0)" } ?? ""), \(item.songCount) songs")
        .accessibilityIdentifier("lineupEra.\(item.id)")
    }

    // MARK: dock: mini player and the Home / Library / Search row in one glass bar

    @ViewBuilder private var dockPanel: some View {
        VStack(spacing: 2) {
            if let era = model.playing, let song = model.playingSong {
                HStack(spacing: 12) {
                    SkinHomeMiniOpen(model: model) {
                        HStack(spacing: 12) {
                            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                                .font(S.font(S.body, .semibold)).lineLimit(1)
                            Spacer(minLength: 8)
                        }
                    }
                    SkinHomePlayPause(model: model, color: S.ink, size: 20)
                }
                .padding(.horizontal, 10).padding(.top, 6)
            }
            SkinHomeTabRow(model: model, font: S.font(S.small, .semibold), on: S.accent(scene.tint), off: S.dim)
                .padding(.horizontal, 10).padding(.vertical, 2)
        }
    }

    private var dock: some View {
        Group {
            if still {
                dockPanel.background {
                    RoundedRectangle(cornerRadius: 32, style: .continuous).fill(saverLook ? Color.black : S.dark(scene.tint, level: 0.12))
                        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
                }
            } else {
                GlassPanel(corner: 32) { dockPanel }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
