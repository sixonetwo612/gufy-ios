import SwiftUI

// Title card: the album page. The title card on top, a billing block (album, facts, producers),
// Play and Shuffle, then "Scenes": every song a row with its running timecode, a small still, title, length.
struct TitleCardAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let accent = TitleCardStyle.accent(model.era.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TitleCardFrame(era: model.era, logoWidth: 262, logoY: 0.54, footVeil: 0.6)
                    .frame(height: TitleCardStyle.cardHeightAlbum)
                billing
                    .padding(.horizontal, TitleCardStyle.edge)
                    .padding(.top, 12)
                buttons(accent: accent)
                    .padding(.horizontal, TitleCardStyle.edge)
                    .padding(.top, 16)
                Text("Scenes")
                    .font(TitleCardStyle.cond(19, .semibold)).tracking(1.5)
                    .textCase(.uppercase)
                    .padding(.horizontal, TitleCardStyle.edge)
                    .padding(.top, 24).padding(.bottom, 8)
                scenes(accent: accent)
                Color.clear.frame(height: 24)
            }
            .foregroundStyle(TitleCardStyle.ink)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topLeading) {
            if let back = model.back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(TitleCardStyle.ground.opacity(0.55)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(TitleCardStyle.ink)
                .accessibilityLabel("Back").accessibilityIdentifier("skinBack")
                .padding(.leading, 12).padding(.top, 4)
            }
        }
        .background { (saverLook ? Color.black : TitleCardStyle.ground).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
    }

    // MARK: billing block

    private var billing: some View {
        let producers = TitleCardCredits.top(model.tracks, limit: 5)
        return VStack(alignment: .leading, spacing: 8) {
            Text(model.era.title)
                .font(TitleCardStyle.cond(19, .semibold)).tracking(1.5)
                .textCase(.uppercase).lineLimit(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.facts.joined(separator: ". "))
                if !producers.isEmpty {
                    Text("Produced by ") + Text(producers.joined(separator: ", ")).foregroundColor(TitleCardStyle.ink)
                }
            }
            .font(TitleCardStyle.text(13))
            .foregroundStyle(TitleCardStyle.dim)
        }
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 10) {
            Button(action: model.playAll) {
                Label("Play", systemImage: "play.fill")
                    .font(TitleCardStyle.text(16, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(accent.opacity(0.28)))
                    .overlay(Capsule().strokeBorder(accent, lineWidth: 1.5))
                    .contentShape(Capsule())
            }
            .accessibilityIdentifier("albumPlay")
            Button(action: model.shuffle) {
                Label("Shuffle", systemImage: "shuffle")
                    .font(TitleCardStyle.text(15, .medium))
                    .frame(width: 128, height: 48)
                    .overlay(Capsule().strokeBorder(TitleCardStyle.ink.opacity(0.3), lineWidth: 1))
                    .contentShape(Capsule())
            }
            .accessibilityIdentifier("albumShuffle")
        }
        .buttonStyle(.plain)
        .foregroundStyle(TitleCardStyle.ink)
    }

    // MARK: scenes

    @ViewBuilder private func scenes(accent: Color) -> some View {
        if model.tracks.isEmpty {
            Text("No scenes yet. Add songs to this album and they appear here with their timecodes.")
                .font(TitleCardStyle.text(13)).foregroundStyle(TitleCardStyle.dim)
                .padding(.horizontal, TitleCardStyle.edge)
        } else {
            // running timecode: 00:00, then the summed lengths
            let starts = model.tracks.reduce(into: [0.0]) { $0.append(($0.last ?? 0) + max(0, $1.duration)) }
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                row(song, index: i, start: starts[i], on: song.id == model.playingID, accent: accent)
            }
        }
    }

    private func row(_ song: SkinSong, index: Int, start: Double, on: Bool, accent: Color) -> some View {
        Button { model.play(index) } label: {
            HStack(spacing: 0) {
                Text(TitleCardStyle.timecode(start))
                    .font(TitleCardStyle.cond(15, .medium).monospacedDigit()).tracking(0.6)
                    .foregroundStyle(on ? accent : TitleCardStyle.dim)
                    .frame(width: 46, alignment: .leading)
                CoverView(thumb: song.thumb ?? model.era.thumb, title: song.album, pixels: 150, corner: 0)
                    .aspectRatio(1, contentMode: .fill)
                    .frame(width: TitleCardStyle.stillSize.width, height: TitleCardStyle.stillSize.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(TitleCardStyle.hair, lineWidth: 1))
                    .padding(.leading, 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                        .font(TitleCardStyle.text(15, .medium))
                        .foregroundStyle(on ? accent : TitleCardStyle.ink).lineLimit(1)
                    Text(song.credit.hasPrefix("prod.") ? String(song.credit.dropFirst(5)).trimmingCharacters(in: .whitespaces) : song.credit)
                        .font(TitleCardStyle.text(11)).foregroundStyle(TitleCardStyle.dim).lineLimit(1)
                }
                .padding(.horizontal, 14)
                Spacer(minLength: 0)
                Text(TitleCardStyle.timecode(song.duration))
                    .font(TitleCardStyle.cond(15, .medium).monospacedDigit()).tracking(0.6)
                    .foregroundStyle(TitleCardStyle.dim)
            }
            .padding(.horizontal, TitleCardStyle.edge)
            .frame(height: TitleCardStyle.rowHeight)
            .overlay(alignment: .leading) {
                if on { Rectangle().fill(accent).frame(width: 3).padding(.vertical, 8) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}
