import SwiftUI

// X-ray: the album page. The era's logo, the cover with "<artist>, <year>" and how many songs the tracker has,
// one segmented bar for the tracker's counts, Play and Shuffle, then the library's songs. Each song has a dot
// (full file / snippet / not in the tracker), its quality and type in Geist Mono, and the day it leaked.
// Songs only the tracker knows are left out: this page lists what you can play.
struct XrayAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @State private var facts: EraFacts?

    var body: some View {
        let accent = XrayStyle.accent(model.era.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topRow
                SkinArtView(era: model.era, slot: .logo, contentMode: .fit, skin: XrayStyle.look, titleSize: 34)
                    .frame(height: 80)
                    .padding(.horizontal, XrayStyle.edge)
                    .accessibilityLabel(model.era.albumTitle)
                intro
                    .padding(.horizontal, XrayStyle.edge)
                    .padding(.top, 16)
                if let tally = facts?.tally, !tally.isEmpty {
                    XrayCountBar(tally: tally, accent: accent)
                        .padding(.horizontal, XrayStyle.edge)
                        .padding(.top, 20)
                }
                buttons(accent: accent)
                    .padding(.horizontal, XrayStyle.edge)
                    .padding(.top, 20)
                // in its own stack, so the gap goes above the list once, not on every row
                VStack(alignment: .leading, spacing: 0) { songs(accent: accent) }
                    .padding(.top, 16)
                Color.clear.frame(height: 24)
            }
            .foregroundStyle(XrayStyle.ink)
        }
        .scrollIndicators(.hidden)
        .background { XrayGround(era: model.era, veil: 0.6).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
        // the tracker is read once per album (and again when the art arrives), never in body
        .task(id: "\(model.albumID)|\(model.era.art == nil)") {
            guard !thumbnail else { return }
            facts = model.tracker()
            await model.prepareBooklet()
            guard !Task.isCancelled else { return }
            facts = model.tracker()
        }
    }

    // MARK: top

    private var topRow: some View {
        HStack {
            if let back = model.back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back").accessibilityIdentifier("skinBack")
            }
            Spacer()
        }
        .frame(height: 44)
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private var intro: some View {
        HStack(spacing: 14) {
            SkinStillCover(era: model.era, contentMode: .fill)
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(XrayStyle.hair, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(artistLine).font(XrayStyle.text(17, .semibold)).lineLimit(1)
                Text(countLine).font(XrayStyle.text(14)).foregroundStyle(XrayStyle.dim).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    /// "Aurora Vale, 2022"; no year when the library does not know it.
    private var artistLine: String {
        guard let year = model.tracks.compactMap(\.year).first else { return model.era.artist }
        return "\(model.era.artist), \(year)"
    }

    /// "6 songs, 12 in the tracker"; just the songs when no tracker has the era.
    private var countLine: String {
        let own = model.tracks.count == 1 ? "1 song" : "\(model.tracks.count) songs"
        guard let facts else { return own }
        return "\(own), \(facts.songs.count) in the tracker"
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 10) {
            GlassCapsuleButton(title: "Play", systemImage: "play.fill", filled: true, tint: accent, ink: .black,
                               font: XrayStyle.text(16, .semibold), id: "albumPlay", action: model.playAll)
            GlassCapsuleButton(title: "Shuffle", systemImage: "shuffle", font: XrayStyle.text(16, .semibold),
                               id: "albumShuffle", action: model.shuffle)
            Spacer(minLength: 0)
        }
    }

    // MARK: songs

    @ViewBuilder private func songs(accent: Color) -> some View {
        if model.tracks.isEmpty {
            Text("No songs here yet. Add some and they line up with what the tracker knows.")
                .font(XrayStyle.text(14)).foregroundStyle(XrayStyle.dim)
                .padding(.horizontal, XrayStyle.edge)
        } else {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                row(song, index: i, on: song.id == model.playingID, accent: accent)
            }
        }
    }

    private func row(_ song: SkinSong, index: Int, on: Bool, accent: Color) -> some View {
        let found = facts?.song(matching: song.version.map { "\(song.title) [\($0)]" } ?? song.title)
        let status = XrayStatus.of(found)
        let quality = found?.quality ?? song.quality
        let title = song.version.map { "\(song.title) [\($0)]" } ?? song.title
        return Button { model.play(index) } label: {
            HStack(spacing: 10) {
                XrayDot(status: status, color: on ? accent : XrayStyle.dim)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if on { Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(accent) }
                        Text(title).font(XrayStyle.text(16, on ? .semibold : .medium))
                            .foregroundStyle(on ? accent : XrayStyle.ink).lineLimit(2)
                    }
                    Text(song.credit).font(XrayStyle.text(12)).foregroundStyle(XrayStyle.faint).lineLimit(1)
                }
                .layoutPriority(1)      // the title gets the room first
                Spacer(minLength: 6)
                // no facts, no column, so the title has the whole row
                if quality != nil || found?.kind != nil {
                    VStack(alignment: .trailing, spacing: 2) {
                        if let quality { Text(quality).font(XrayStyle.mono(12, .medium)).lineLimit(1) }
                        if let kind = found?.kind { Text(kind).font(XrayStyle.mono(11)).foregroundStyle(XrayStyle.dim).lineLimit(1) }
                    }
                    .frame(minWidth: 56, maxWidth: 120, alignment: .trailing)
                }
                if let leaked = found?.leaked {
                    Text(leaked.text).font(XrayStyle.mono(11)).foregroundStyle(XrayStyle.dim)
                        .lineLimit(2).multilineTextAlignment(.trailing)
                        .frame(width: 86, alignment: .trailing)
                }
            }
            .padding(.horizontal, XrayStyle.edge)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .top) {
                Rectangle().fill(XrayStyle.hair).frame(height: 1).padding(.horizontal, XrayStyle.edge)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(status.words)")
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}
