import SwiftUI

// "Made for you": a row of mix cards, each tinted by the first song's cover.
struct MadeForYouShelf: View {
    @EnvironmentObject private var mixes: MixesModel

    var body: some View {
        if !mixes.mixes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VelvetSectionTitle("Made for you")
                    Spacer()
                    NavigationLink(value: PageRoute.madeForYou) {
                        Text("See all").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .padding(.trailing, 20)
                    .accessibilityIdentifier("madeForYouAll")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(mixes.shownMixes) { MixCardLink(mix: $0).frame(width: 160) }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }
}

// Every mix at once, two cards to a row on a phone and more on an iPad: the "Made for you" page.
struct MadeForYouGrid: View {
    @EnvironmentObject private var mixes: MixesModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
            ForEach(mixes.shownMixes) { MixCardLink(mix: $0) }
        }
        .padding(.horizontal, 20)
    }
}

private struct MixCardLink: View {
    let mix: Mix

    var body: some View {
        NavigationLink {
            MixView(mix: mix)
        } label: {
            MixCard(mix: mix)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mixCard")
    }
}

extension MixesModel {
    // The mixes that get a card. A mix with too few songs left (held back) is not shown.
    var shownMixes: [Mix] {
        mixes.filter { tracks(of: $0).count >= MixMath.shownMinimum($0.id) }
    }
}

// As wide as its place allows.
private struct MixCard: View {
    @EnvironmentObject private var mixes: MixesModel
    let mix: Mix

    var body: some View {
        let songs = mixes.tracks(of: mix)
        let first = songs.first
        CoverTintReader(thumb: first?.thumb, title: first?.title ?? mix.title) { tint in
            let colour = tint.map { Velvet.Color.from($0) } ?? Velvet.Color.primary
            let shape = RoundedRectangle(cornerRadius: Velvet.Shape.hero / 1.4, style: .continuous)
            VStack(alignment: .leading, spacing: 10) {
                CoverView(thumb: first?.thumb, title: first?.title ?? mix.title, pixels: 200, corner: 12)
                    .frame(width: 64)
                Spacer(minLength: 0)
                Text(mixes.name(of: mix))
                    .font(Velvet.Font.serif(20, relativeTo: .title3))
                    .foregroundColor(Velvet.Color.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(songs.count == 1 ? "1 song" : "\(songs.count) songs")
                    .font(Velvet.Font.caps)
                    .foregroundColor(Velvet.Color.muted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 190, maxHeight: 190, alignment: .topLeading)
            .background(
                shape.fill(LinearGradient(colors: [colour.opacity(tint == nil ? 0.20 : 0.55), colour.opacity(0.12)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(shape.stroke(colour.opacity(0.30), lineWidth: 1))
            )
        }
        .frame(height: 190)
    }
}

// The small "Your week" card on Home: the first line of the AI recap. Taps open the stats.
struct YourWeekCard: View {
    @EnvironmentObject private var mixes: MixesModel
    let open: () -> Void

    var body: some View {
        if let recap = mixes.recap {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("YOUR WEEK", systemImage: "sparkles")
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.primary)
                    Text(recap.text)
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .velvetCard(radius: Velvet.Shape.hero / 1.4)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("yourWeekCard")
        }
    }
}

// The full recap at the top of the Stats page.
struct RecapCard: View {
    @EnvironmentObject private var mixes: MixesModel

    var body: some View {
        if let recap = mixes.recap {
            VStack(alignment: .leading, spacing: 10) {
                Label("YOUR WEEK, IN WORDS", systemImage: "sparkles")
                    .font(Velvet.Font.caps)
                    .foregroundColor(Velvet.Color.primary)
                Text(recap.text)
                    .font(Velvet.Font.serif(19, relativeTo: .title3))
                    .foregroundColor(Velvet.Color.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Written on this phone")
                    .font(Velvet.Font.medium(11, relativeTo: .caption2))
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .velvetCard(radius: Velvet.Shape.hero / 1.4)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("recapCard")
        }
    }
}

// One mix, laid out like an album page.
struct MixView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var mixes: MixesModel
    let mix: Mix

    var body: some View {
        let tracks = mixes.tracks(of: mix)
        let first = tracks.first
        CoverTintReader(thumb: first?.thumb, title: first?.title ?? mix.title) { tint in
            page(tracks: tracks, first: first, tint: tint)
        }
    }

    private func page(tracks: [Track], first: Track?, tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return ScrollView {
            VStack(spacing: 20) {
                HStack {
                    VelvetBackPill()
                    Spacer()
                }
                .padding(.horizontal, 20)

                VStack(spacing: 8) {
                    CoverView(thumb: first?.thumb, title: first?.title ?? mix.title, pixels: 600,
                              corner: Velvet.Shape.cover)
                        .frame(width: 220)
                        .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                        .padding(.bottom, 12)
                    Text(mixes.name(of: mix))
                        .font(Velvet.Font.albumTitle)
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("mixTitle")
                    Text(mix.blurb)
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(accent)
                        .multilineTextAlignment(.center)
                    Text((tracks.count == 1 ? "1 song" : "\(tracks.count) songs").uppercased())
                        .font(Velvet.Font.caps)
                        .foregroundColor(Velvet.Color.muted)
                    HStack(spacing: 10) {
                        Button(action: { player.play(tracks: tracks, from: 0, shuffle: false) }) {
                            Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: true))
                        .accessibilityIdentifier("mixPlay")
                        Button(action: { player.playShuffled(tracks: tracks) }) {
                            Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityIdentifier("mixShuffle")
                    }
                    .padding(.top, 10)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(HeroBackground(tint: tint))
                .padding(.horizontal, 16)

                LazyVStack(spacing: 4) {
                    ForEach(Array(tracks.indices), id: \.self) { index in
                        CardTrackRow(queue: tracks, index: index, showNumber: true, numberByPosition: true, accent: accent)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .velvetBackground(tint)
        .tint(accent)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}
