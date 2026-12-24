import SwiftUI

// Case: the album page. The open case with booklet pages behind it, logo, facts, Play and Shuffle, song list.
// Between the header and Play: the "Booklet: 7 covers, the era story, credits" row, which opens the booklet sheet.
struct CaseAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    // The booklet reads the tracker, so it is loaded once here, never in body.
    @State private var booklet: SkinBooklet?
    @State private var showBooklet = false

    var body: some View {
        let accent = CaseStyle.accent(model.era.tint)
        GeometryReader { geo in
            let side = min(300, geo.size.width - CaseOpenCase.spine - CaseOpenCase.step * 3 - 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    CaseOpenCase(era: model.era, side: side, pages: 3)
                        .padding(.leading, 12)
                        .padding(.top, 56)
                    header
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                    if let line = booklet?.line {
                        CaseBookletRow(line: line) {
                            booklet = model.booklet()
                            showBooklet = true
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                    }
                    buttons(accent: accent)
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                        .padding(.bottom, 16)
                    ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                        let on = song.id == model.playingID
                        SkinTrackRow(song: song, index: i, isPlaying: on, accent: accent,
                                     titleFont: CaseStyle.font(15, .semibold)) { model.play(i) }
                            .padding(.horizontal, 24)
                            .background(on ? accent.opacity(0.12) : Color.clear)
                            .overlay(alignment: .leading) {
                                if on { Rectangle().fill(accent.opacity(0.8)).frame(width: 3) }
                            }
                            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
                    }
                    Color.clear.frame(height: 24)
                }
                .foregroundStyle(CaseStyle.ink)
            }
            .overlay(alignment: .topLeading) {
                if let back = model.back {
                    GlassCircleButton(systemImage: "chevron.left", size: 44, label: "Back", id: "skinBack", action: back)
                        .padding(.leading, 16).padding(.top, 4)
                }
            }
        }
        .background {
            ZStack(alignment: .top) {
                if saverLook {
                    Color.black
                } else {
                    CaseStyle.dark(model.era.tint, level: 0.1)
                    SkinBlurredCover(era: model.era, darken: 0.3)
                        .frame(height: 640)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                }
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(!thumbnail)
        // art arrives late, so load again when it does
        .task(id: "\(model.albumID)|\(model.era.art == nil)") {
            guard !thumbnail else { return }  // a swap thumbnail has no use for it
            booklet = model.booklet()
            await model.prepareBooklet()      // the era story may still be on disk only
            guard !Task.isCancelled else { return }
            booklet = model.booklet()
        }
        .sheet(isPresented: $showBooklet) {
            if let booklet { CaseBookletView(era: model.era, booklet: booklet) }
        }
    }

    /// Facts on the left, the flat name logo on the right.
    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(model.facts.enumerated()), id: \.offset) { i, line in
                    Text(line)
                        .font(CaseStyle.font(13, i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? CaseStyle.ink : CaseStyle.ink.opacity(0.72))
                }
            }
            Spacer(minLength: 0)
            SkinArtView(era: model.era, slot: .logo, skin: CaseStyle.look, titleSize: 28)
                .frame(maxWidth: 196)
                .frame(height: 90)
                .accessibilityLabel(model.era.albumTitle)
        }
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 12) {
            Button(action: model.playAll) {
                Label("Play", systemImage: "play.fill")
                    .font(CaseStyle.font(15, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(accent.opacity(0.28)))
                    .stillMaterial(in: Capsule())
                    .overlay(Capsule().strokeBorder(accent.opacity(0.8), lineWidth: 1))
            }
            .accessibilityIdentifier("albumPlay")
            Button(action: model.shuffle) {
                Label("Shuffle", systemImage: "shuffle")
                    .font(CaseStyle.font(15, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .stillMaterial(in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            }
            .accessibilityIdentifier("albumShuffle")
        }
        .buttonStyle(.plain)
    }
}
