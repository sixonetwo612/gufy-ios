import SwiftUI

// Pick up to five lyric lines and share them as a picture.
struct LyricShareSheet: View {
    let track: Track
    let lines: [LyricLine]
    let current: Int?          // the line playing now (timed lyrics only)
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var cover: UIImage?
    @State private var pick: LyricPick
    @State private var format: ShareFormat = .story

    init(track: Track, lines: [LyricLine], current: Int?) {
        self.track = track
        self.lines = lines
        self.current = current
        _pick = State(initialValue: LyricPick(lines: lines, current: current))
    }

    var body: some View {
        let texts = pick.texts(in: lines)
        VStack(spacing: 12) {
            HStack {
                Text("Share lyrics")
                    .font(Velvet.Font.serif(24, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Button("Done") { dismiss() }
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("shareDone")
            }
            if let cover = cover {
                ShareCardPreview(format: format, card: LyricShareCard(track: track, cover: cover, texts: texts, size: format.size))
                    .frame(height: 230)
            }
            Text(pick.picked.isEmpty ? "Pick up to \(LyricPick.limit) lines"
                 : "\(pick.picked.count) of \(LyricPick.limit) picked")
                .font(Velvet.Font.medium(14, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.muted)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(lines.indices, id: \.self) { index in
                        if LyricPick.canPick(lines, index) { row(index) }
                    }
                }
            }
            if let cover = cover {
                ShareControls(format: $format, fileName: ShareFileName.make(title: track.title, artist: track.shownArtist),
                              shareTitle: track.title, renderKey: texts.joined(separator: "\n"), shareId: "lyricShareSend") { shape in
                    LyricShareCard(track: track, cover: cover, texts: texts, size: shape.size)
                }
                .disabled(texts.isEmpty)
            }
        }
        .padding(20)
        .background(Velvet.Color.groundFoot.ignoresSafeArea())
        .presentationDetents([.large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lyricShareSheet")
        .task(id: track.key) {
            cover = await CoverPicture.load(track: track, model: model)
        }
    }

    private func row(_ index: Int) -> some View {
        let on = pick.isPicked(index)
        return Button {
            pick.toggle(index, in: lines)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(on ? Velvet.Color.primary : Velvet.Color.faint)
                Text(lines[index].text)
                    .font(Velvet.Font.medium(17, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .background(on ? Velvet.Color.cardRaised : Velvet.Color.card, in: RoundedRectangle(cornerRadius: 12))
            .opacity(!on && pick.isFull ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lines[index].text)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("lyricPick-\(index)")
    }
}

// The picture: the cover blurred behind a dark layer, the lines big, title and artist below.
struct LyricShareCard: View {
    let track: Track
    let cover: UIImage
    let texts: [String]
    let size: CGSize

    var body: some View {
        let story = size.height > size.width * 1.2
        let letters = texts.reduce(0) { $0 + $1.count }
        // Fewer words get bigger type; many words get smaller (and shrink further if they must).
        let baseSize: CGFloat = letters > 200 ? 46 : (letters > 110 ? 58 : 72)
        let fontSize: CGFloat = story ? baseSize : baseSize * 0.9
        ZStack {
            Image(uiImage: cover)
                .resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 70)
                .clipped()
            Color.black.opacity(0.62)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: fontSize * 0.45) {
                    ForEach(texts.indices, id: \.self) { i in
                        Text(texts[i])
                            .font(Velvet.Font.serif(fontSize, relativeTo: .largeTitle))
                            .foregroundColor(Velvet.Color.text)
                            .multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.4)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 8) {
                    Text(track.title)
                        .font(Velvet.Font.semibold(40, relativeTo: .title2))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(2).minimumScaleFactor(0.5)
                    Text(track.shownArtist)
                        .font(Velvet.Font.medium(32, relativeTo: .title3))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(2).minimumScaleFactor(0.5)
                    Text("Gufy")
                        .font(Velvet.Font.bold(26, relativeTo: .caption))
                        .tracking(6)
                        .foregroundColor(Velvet.Color.text.opacity(0.5))
                        .padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 90)
            .padding(.vertical, story ? 160 : 90)
        }
        .frame(width: size.width, height: size.height)
    }
}
