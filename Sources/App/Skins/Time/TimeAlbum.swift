import SwiftUI

// Time: the album page. The era's scene and logo, Play and Shuffle, the era story, the dated events on a small
// rail, a bar of how many songs are full / OG file / snippet / unreleased, then the songs.
// The tracker is read once when the page appears; with none, those parts simply are not there.
struct TimeAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var facts: EraFacts?

    var body: some View {
        let accent = TimeStyle.accent(model.era.tint)
        let ground = saverLook ? Color.black : TimeStyle.ground(model.era.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(ground)
                buttons(accent: accent).padding(.horizontal, TimeStyle.edge).padding(.top, 4)
                story.padding(.horizontal, TimeStyle.edge).padding(.top, 20)
                events(accent: accent).padding(.horizontal, TimeStyle.edge)
                counts(accent: accent).padding(.horizontal, TimeStyle.edge)
                // in its own stack, so the gap goes above the list once, not on every row
                VStack(alignment: .leading, spacing: 0) { songs(accent: accent) }
                    .padding(.top, 16)
                Color.clear.frame(height: 24)
            }
            .foregroundStyle(TimeStyle.ink)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            if let back = model.back {
                GlassCircleButton(systemImage: "chevron.left", size: 44, label: "Back", id: "skinBack", action: back)
                    .padding(.leading, 16).padding(.top, 4)
            }
        }
        .background { ground.ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        // art arrives late, so load again when it does
        .task(id: "\(model.albumID)|\(model.era.art == nil)") {
            guard !thumbnail else { return }
            facts = model.tracker()
            await model.prepareBooklet()          // the saved tracker copies may still be on disk only
            guard !Task.isCancelled else { return }
            facts = model.tracker()
        }
    }

    // MARK: top

    private func hero(_ ground: Color) -> some View {
        ZStack(alignment: .bottomLeading) {
            if !saverLook {
                // the picture is laid over an empty box, so its fill can never widen the page
                Color.clear.frame(maxWidth: .infinity).frame(height: 300)
                    .overlay { SkinArtView(era: model.era, slot: .scene, contentMode: .fill) }
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
            VStack(alignment: .leading, spacing: 6) {
                SkinArtView(era: model.era, slot: .logo, skin: TimeStyle.look, titleSize: 40)
                    .frame(maxWidth: 260, alignment: .leading)
                    .frame(height: 64)
                    .accessibilityLabel(model.era.albumTitle)
                ForEach(Array(model.facts.enumerated()), id: \.offset) { i, line in
                    Text(line).font(TimeStyle.text(13, i == 0 ? .medium : .regular))
                        .foregroundStyle(i == 0 ? TimeStyle.ink : TimeStyle.dim)
                }
            }
            .padding(.horizontal, TimeStyle.edge).padding(.bottom, 12)
        }
        // no picture under Saver: just room for the back button above the logo
        .frame(height: saverLook ? 188 : 300, alignment: .bottom)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 10) {
            GlassCapsuleButton(title: "Play", systemImage: "play.fill", filled: true, tint: accent, ink: .black,
                               font: TimeStyle.text(15, .semibold), id: "albumPlay", action: model.playAll)
            GlassCapsuleButton(title: "Shuffle", systemImage: "shuffle", font: TimeStyle.text(15, .semibold),
                               id: "albumShuffle", action: model.shuffle)
            Spacer(minLength: 0)
        }
    }

    // MARK: story, events, counts

    @ViewBuilder private var story: some View {
        let lines = TimeText.sentences(facts?.story ?? "", max: 3)
        if !lines.isEmpty {
            Text(lines.joined(separator: " "))
                .font(TimeStyle.text(14)).lineSpacing(3).foregroundStyle(TimeStyle.ink.opacity(0.9))
        }
    }

    /// Dated events down a thin rail: the date in the accent, what happened beside it.
    @ViewBuilder private func events(accent: Color) -> some View {
        let list = (facts?.events ?? []).sorted { $0.date < $1.date }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, e in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(e.date.text).font(TimeStyle.text(12, .medium)).foregroundStyle(accent)
                            .frame(width: 96, alignment: .leading)
                        Text(e.text).font(TimeStyle.text(13)).foregroundStyle(TimeStyle.ink.opacity(0.9))
                        Spacer(minLength: 0)
                    }
                    .overlay(alignment: .leading) {
                        Circle().fill(accent).frame(width: 5, height: 5).offset(x: -14)
                    }
                }
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) { Rectangle().fill(TimeStyle.hair).frame(width: 1) }
            .padding(.top, 16)
        }
    }

    /// One bar split by how many songs are full, an OG file, a snippet, or unreleased; only when the tracker gave counts.
    @ViewBuilder private func counts(accent: Color) -> some View {
        if let tally = facts?.tally, !tally.isEmpty {
            let raw: [(String, Int, Double)] = [
                ("full", tally.full ?? 0, 1), ("OG file", tally.ogFiles ?? 0, 0.6),
                ("snippet", tally.snippets ?? 0, 0.3), ("unreleased", tally.unreleased ?? 0, 0),
            ]
            let parts = raw.filter { $0.1 > 0 }
            let total = max(1, parts.reduce(0) { $0 + $1.1 })
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                            let w = max(4, (geo.size.width - 6) * CGFloat(p.1) / CGFloat(total))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(accent.opacity(p.2))
                                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(accent.opacity(0.7), lineWidth: p.2 == 0 ? 1 : 0))
                                .frame(width: w)
                        }
                    }
                }
                .frame(height: 8)
                HStack(spacing: 14) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(p.1)").font(TimeStyle.year(20)).foregroundStyle(TimeStyle.ink)
                            Text(p.0).font(TimeStyle.text(12)).foregroundStyle(TimeStyle.dim)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.top, 18)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: songs

    @ViewBuilder private func songs(accent: Color) -> some View {
        if model.tracks.isEmpty {
            Text("No songs here yet. Add some and they line up under the years.")
                .font(TimeStyle.text(14)).foregroundStyle(TimeStyle.dim)
                .padding(.horizontal, TimeStyle.edge)
        } else {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                SkinTrackRow(song: song, index: i, isPlaying: song.id == model.playingID, accent: accent,
                             titleFont: TimeStyle.text(15, .medium)) { model.play(i) }
                    .padding(.horizontal, TimeStyle.edge)
            }
        }
    }
}
