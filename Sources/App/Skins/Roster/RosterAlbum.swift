import SwiftUI

// Roster: the album page. The era's figure breaks out of the right edge over the era's scene, the logo and facts
// on the left, the tracker counts as bars, Play and Shuffle, then the song list.
struct RosterAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    // The tracker's facts, read once when the page appears (never in body).
    @State private var facts: EraFacts?

    private static let heroHeight: CGFloat = 340

    var body: some View {
        let accent = RosterStyle.accent(model.era.tint)
        let rows = RosterStats.rows(facts)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .padding(.top, 52)
                if !rows.isEmpty {
                    RosterStatBars(rows: rows, accent: accent)
                        .padding(.horizontal, RosterStyle.edge)
                        .padding(.top, 16)
                }
                buttons(accent: accent)
                    .padding(.horizontal, RosterStyle.edge)
                    .padding(.top, 16)
                // in its own stack, so the gap goes above the list once, not on every row
                VStack(alignment: .leading, spacing: 0) { songs(accent: accent) }
                    .padding(.top, 20)
                Color.clear.frame(height: 24)
            }
            .foregroundStyle(.white)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            if let back = model.back {
                RosterBackButton(action: back).padding(.leading, 12).padding(.top, 4)
            }
        }
        .background { RosterBackdrop(era: model.era, veil: 0.6, darkBelow: true).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        // art arrives late, so load again when it does
        .task(id: "\(model.albumID)|\(model.era.art == nil)") {
            guard !thumbnail else { return }
            facts = model.tracker()
            await model.prepareBooklet()
            guard !Task.isCancelled else { return }
            facts = model.tracker()
        }
    }

    // MARK: figure, logo, facts

    private var hero: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                RosterFigure(era: model.era)
                    .frame(width: w * 0.62, height: geo.size.height)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(saverLook ? 0 : 0.5), radius: 8, y: 4)
                    .frame(width: w, height: geo.size.height, alignment: .bottomTrailing)
                VStack(alignment: .leading, spacing: 8) {
                    RosterLogo(era: model.era, width: 200, height: 72)
                    Text(model.facts.first ?? model.era.albumTitle)
                        .font(RosterStyle.text(15, .medium)).lineLimit(2)
                    if model.facts.count > 1 {
                        Text(model.facts.dropFirst().joined(separator: ". "))
                            .font(RosterStyle.text(13)).foregroundStyle(RosterStyle.dim).lineLimit(2)
                    }
                }
                .frame(width: w * 0.5, alignment: .leading)
                .padding(.leading, RosterStyle.edge)
            }
        }
        .frame(height: Self.heroHeight)
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 12) {
            RosterButton(title: "Play", icon: "play.fill", filled: true, accent: accent, id: "albumPlay", action: model.playAll)
            RosterButton(title: "Shuffle", icon: "shuffle", filled: false, accent: accent, id: "albumShuffle", action: model.shuffle)
            Spacer(minLength: 0)
        }
    }

    // MARK: the song list

    @ViewBuilder private func songs(accent: Color) -> some View {
        if model.tracks.isEmpty {
            Text("No songs here yet. Add some and they line up under the figure.")
                .font(RosterStyle.text(14)).foregroundStyle(RosterStyle.dim)
                .padding(.horizontal, RosterStyle.edge)
        } else {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                row(song, index: i, on: song.id == model.playingID, accent: accent)
            }
        }
    }

    private func row(_ song: SkinSong, index: Int, on: Bool, accent: Color) -> some View {
        let title = song.version.map { "\(song.title) [\($0)]" } ?? song.title
        return Button { model.play(index) } label: {
            HStack(spacing: 12) {
                Text("\(song.number ?? index + 1)")
                    .font(RosterStyle.num(12))
                    .foregroundStyle(on ? accent : RosterStyle.dim)
                    .frame(width: 24, alignment: .trailing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(RosterStyle.text(16, on ? .semibold : .regular))
                        .foregroundStyle(on ? accent : Color.white).lineLimit(1)
                    Text(song.credit).font(RosterStyle.text(12)).foregroundStyle(RosterStyle.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(SkinText.clock(song.duration)).font(RosterStyle.num(12))
                    .foregroundStyle(on ? accent : RosterStyle.dim)
            }
            .padding(.horizontal, RosterStyle.edge)
            .frame(minHeight: 56)
            .overlay(alignment: .leading) {
                if on { Rectangle().fill(accent).frame(width: 3).padding(.vertical, 10) }
            }
            .overlay(alignment: .top) {
                Rectangle().fill(RosterStyle.hair).frame(height: 1).padding(.horizontal, RosterStyle.edge)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}
