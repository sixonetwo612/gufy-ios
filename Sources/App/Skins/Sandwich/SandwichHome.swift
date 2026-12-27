import SwiftUI

// Sandwich, Home: one wide strip per era, each a small sandwich (scene or blurred cover, logo on the
// left, figure on the right poking above the strip). A glass mini-player floats at the bottom.
struct SandwichHome: View {
    let model: HomeScreenModel
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let basis = model.playing ?? model.eras.first?.era ?? SkinEraArt.sample
        let palette = SandwichPalette(basis)
        GeometryReader { geo in
            let stripWidth = geo.size.width - 32
            ZStack {
                (saverLook ? Color.black : palette.dark).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        LazyVStack(spacing: 36) {
                            ForEach(model.eras) { item in
                                SandwichStrip(item: item, width: stripWidth) { model.openAlbum(item.id) }
                            }
                        }
                        .padding(.top, 40)
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        // The skin's own chrome: the mini-player (only while something plays) and the Home / Library / Search row.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let song = model.playingSong { miniPlayer(song, palette: palette) }
                tabRow(palette)
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .modifier(SkinBarGround(ground: saverLook ? Color.black : palette.dark))
        }
    }

    /// The glass strip behind the mini-player and the row; a solid fill while still (Saver, Low Power Mode).
    private func glass<S: InsettableShape>(_ shape: S, _ palette: SandwichPalette) -> some View {
        ZStack {
            if still {
                shape.fill((saverLook ? Color.black : palette.dark).opacity(0.94))
            } else {
                shape.fill(.ultraThinMaterial).fxMarker(.blur)
                shape.fill(palette.dark.opacity(0.45))
            }
            shape.strokeBorder(.white.opacity(0.2), lineWidth: 1)
        }
    }

    private func tabRow(_ palette: SandwichPalette) -> some View {
        SkinHomeTabRow(model: model, font: .sandwich(12, .medium), on: palette.accent, off: .white.opacity(0.68))
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background { glass(Capsule(), palette) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(model.artistName)
                .font(.sandwich(30, .bold)).tracking(-0.6)
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            SandwichIconButton(systemImage: "cube", label: "Album shelf", id: "skinShelf", action: model.openShelf)
            SandwichIconButton(systemImage: "sparkles", label: "Made for you", id: "skinMadeForYou",
                               action: model.openMadeForYou)
            SandwichIconButton(systemImage: "gearshape", label: "Settings", id: "skinSettings", action: model.openSettings)
            SandwichIconButton(systemImage: "magnifyingglass", label: "Search", id: "skinSearch", action: model.openSearch)
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }

    private func miniPlayer(_ song: SkinSong, palette: SandwichPalette) -> some View {
        let card = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return HStack(spacing: 12) {
            SkinHomeMiniOpen(model: model) {
                HStack(spacing: 12) {
                    SkinArtView(era: model.playing ?? SkinEraArt.sample, slot: .cover, contentMode: .fill)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                            .font(.sandwich(15, .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(model.playing?.title ?? song.album)
                            .font(.sandwich(13)).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
            }
            SkinHomePlayPause(model: model, color: palette.accent)
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 8)
        .background { glass(card, palette) }
    }
}

/// One era strip: 140 pt tall, radius 26.
private struct SandwichStrip: View {
    let item: HomeEra
    let width: CGFloat
    let action: () -> Void

    @Environment(\.saverLook) private var saverLook

    private var facts: String {
        var s = "\(item.songCount) \(item.songCount == 1 ? "song" : "songs")"
        if let y = item.year { s += ", \(y)" }
        return s
    }

    var body: some View {
        let palette = SandwichPalette(item.era)
        let hasFigure = item.era.source(.figure) == .figure
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Button(action: action) {
            ZStack(alignment: .topLeading) {
                // the scene (or blurred cover) with a dark left side for the logo and text
                ZStack {
                    SkinArtView(era: item.era, slot: .scene, contentMode: .fill)
                        .frame(width: width, height: 140).clipped()
                    LinearGradient(colors: [palette.dark.opacity(0.72), palette.dark.opacity(0.1)],
                                   startPoint: .leading, endPoint: UnitPoint(x: 0.7, y: 0.5))
                }
                .frame(width: width, height: 140)
                .clipShape(shape)
                // the name logo on the left
                SkinArtView(era: item.era, slot: .logo, skin: .sandwich, titleSize: 26)
                    .frame(width: width * 0.46, height: 72, alignment: .leading)
                    .padding(.leading, 18).padding(.top, 30)
                Text(facts).font(.sandwich(12, .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(saverLook ? Color.black : palette.dark.opacity(0.72)))
                    .padding(.leading, 18).padding(.top, 107)
                if item.isPlaying {
                    Circle().fill(palette.accent).frame(width: 8, height: 8).padding(.leading, 20).padding(.top, 16)
                }
                // the figure on the right: head 28 pt above the strip, cut at the strip's bottom edge
                Group {
                    if hasFigure {
                        SandwichFigure(era: item.era)
                            .frame(width: 220, height: 340)
                            .frame(width: 130, height: 168, alignment: .top)
                            .mask(Rectangle().padding(EdgeInsets(top: -40, leading: -120, bottom: 0, trailing: -120)))
                            .shadow(color: .black.opacity(0.6), radius: 8, y: -4)
                            .padding(.top, -28)
                    } else {
                        SandwichFigure(era: item.era, cardSize: 84).padding(.top, 28)
                    }
                }
                .frame(width: width, alignment: .trailing)
                .padding(.trailing, hasFigure ? 30 : 24)
                .frame(width: width, alignment: .trailing)
                .allowsHitTesting(false)
            }
            .frame(width: width, height: 140, alignment: .topLeading)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.era.albumTitle), \(facts)\(item.isPlaying ? ", playing" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("skinEra.\(item.id)")
    }
}
