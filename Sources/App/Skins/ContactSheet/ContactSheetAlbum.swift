import SwiftUI

// Contact sheet: the album page. The name logo and facts on top, then the era's covers as one contact sheet
// (the pick large and circled in grease pencil, the others numbered beside and under it), Play and Shuffle,
// and the song list. Tap a frame to circle another one; the ground follows the pick.
// Not built: the pick reaching the lock screen, widgets and CarPlay (needs an app-wide "chosen cover" field).
struct ContactSheetAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @ObservedObject private var picks = ContactPicks.shared
    // The booklet adds the owner's own pictures; it reads the tracker, so it loads once here, never in body.
    @State private var own: [SkinBookletCover]?

    private var covers: [SkinBookletCover] { own ?? model.era.contactCovers }

    var body: some View {
        let chosen = contactChosenIndex(covers, pick: picks.pick(for: model.era))
        let accent = ContactStyle.accent(model.era.tint)
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    ContactFilmEdge(label: "Contact sheet, \(covers.count) \(covers.count == 1 ? "frame" : "frames")")
                        .padding(.top, 12).padding(.bottom, 8)
                    ContactSheetGrid(era: model.era, covers: covers, chosen: chosen,
                                     width: geo.size.width - ContactToken.margin * 2) {
                        picks.set($0, for: model.era)
                    }
                    buttons(accent: accent).padding(.top, 20)
                    Text("Your pick shows in this look. Tap a frame to circle another.")
                        .font(ContactStyle.font(ContactToken.sizeSmall))
                        .foregroundStyle(ContactStyle.ink.opacity(0.78))
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                        .padding(.vertical, 12)
                    list(accent: accent)
                }
                .padding(.horizontal, ContactToken.margin)
                .foregroundStyle(ContactStyle.ink)
            }
            .scrollIndicators(.hidden)
            .overlay(alignment: .topLeading) {
                if let back = model.back {
                    GlassCircleButton(systemImage: "chevron.left", size: 44, label: "Back", id: "skinBack", action: back)
                        .padding(.leading, ContactToken.margin).padding(.top, 4)
                }
            }
        }
        .background(ContactGround(era: model.era, picture: covers[chosen].picture))
        .allowsHitTesting(!thumbnail)
        // art arrives late, so load again when it does
        .task(id: "\(model.albumID)|\(model.era.art == nil)") {
            guard !thumbnail else { return }
            own = model.booklet()?.covers
        }
    }

    /// The name logo (or the title as text) centred under the back button row, and the facts line.
    private var header: some View {
        VStack(spacing: 6) {
            SkinArtView(era: model.era, slot: .logo, skin: ContactStyle.look, titleSize: 30)
                .frame(maxWidth: 240)
                .frame(height: 72)
                .accessibilityLabel(model.era.albumTitle)
            if let line = model.facts.first {
                Text(line).font(ContactStyle.font(ContactToken.sizeBody)).foregroundStyle(ContactStyle.ink.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 12) {
            GlassCapsuleButton(title: "Play", systemImage: "play.fill", filled: true, tint: accent.opacity(0.55),
                               font: ContactStyle.font(15, .semibold), id: "albumPlay", action: model.playAll)
            GlassCapsuleButton(title: "Shuffle", systemImage: "shuffle",
                               font: ContactStyle.font(15, .semibold), id: "albumShuffle", action: model.shuffle)
        }
        .frame(maxWidth: .infinity)
    }

    private func list(accent: Color) -> some View {
        VStack(spacing: 0) {
            if model.tracks.isEmpty {
                Text("No songs here yet. Add some and they will be numbered like frames.")
                    .font(ContactStyle.font(ContactToken.sizeBody)).foregroundStyle(ContactStyle.ink.opacity(0.78))
                    .padding(.vertical, 24)
            }
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                let on = song.id == model.playingID
                SkinTrackRow(song: song, index: i, isPlaying: on, accent: accent,
                             titleFont: ContactStyle.font(ContactToken.sizeRow, .medium)) { model.play(i) }
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
            }
            Color.clear.frame(height: 32)
        }
    }
}
