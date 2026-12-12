import SwiftUI

// Batch 9d: the Song DNA card at the bottom of Song info (tempo, key, mood, energy and its shape),
// with a Share button that makes a story-sized picture (ShareCardImage).
struct SongDNASection: View {
    let map: SongMap
    @State private var shareFile: URL?

    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var traitsStore = TraitsStore.shared
    // The sheet shows the playing song, so its traits come from the traits store (mood, fallbacks).
    private var dna: SongDNA { SongDNAMath.make(map: map, traits: player.currentTrack.flatMap { traitsStore.traits(for: $0) }) }

    var body: some View {
        let dna = self.dna
        if SongDNACard.hasAnything(dna) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Song DNA")
                        .font(Velvet.Font.semibold(17, relativeTo: .headline))
                        .foregroundColor(Velvet.Color.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    shareButton
                }
                SongDNACard.rows(dna, small: true)
            }
            .padding(14)
            .background(Velvet.Color.card, in: RoundedRectangle(cornerRadius: Velvet.Shape.card))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("songDNASection")
            .task(id: dna) {
                shareFile = nil
                let card = SongDNAShareCard(dna: dna, size: ShareFormat.story.size)
                shareFile = await ShareCardImage.makeFile(card: card, format: .story, name: "Song DNA")
            }
        }
    }

    @ViewBuilder
    private var shareButton: some View {
        let label = Image(systemName: "square.and.arrow.up")
            .foregroundColor(Velvet.Color.text)
            .frame(width: 44, height: 44)
        if let file = shareFile {
            ShareLink(item: file, preview: SharePreview("Song DNA")) { label }
                .accessibilityLabel("Share Song DNA")
                .accessibilityIdentifier("songDNAShare")
        } else {
            label.opacity(0.4)
                .accessibilityLabel("Share Song DNA")
                .accessibilityHint("Not ready yet")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("songDNAShare")
        }
    }
}

// The rows, drawn the same way on the screen (small) and on the share picture (large).
enum SongDNACard {
    static func hasAnything(_ dna: SongDNA) -> Bool {
        dna.bpm != nil || dna.keyName != nil || dna.camelot != nil || dna.mood != nil
            || dna.energy != nil || !dna.shape.isEmpty
    }

    static func tempoText(_ dna: SongDNA) -> String? {
        guard let bpm = dna.bpm else { return nil }
        guard let steady = dna.steady else { return "\(bpm) BPM" }
        return "\(bpm) BPM, \(steady ? "steady" : "loose")"
    }

    static func keyText(_ dna: SongDNA) -> String? {
        switch (dna.keyName, dna.camelot) {
        case let (name?, code?): return "\(name) · \(code)"
        case let (name?, nil): return name
        case let (nil, code?): return code
        default: return nil
        }
    }

    @ViewBuilder
    static func rows(_ dna: SongDNA, small: Bool) -> some View {
        let scale: CGFloat = small ? 1 : 2.6
        VStack(alignment: .leading, spacing: small ? 8 : 28) {
            if let text = tempoText(dna) { row("Tempo", text, scale) }
            if let text = keyText(dna) { row("Key", text, scale) }
            if let mood = dna.mood { row("Mood", mood.title, scale) }
            if let energy = dna.energy { row("Energy", "\(Int((energy * 100).rounded()))%", scale) }
            if !dna.shape.isEmpty {
                ShapeBars(values: dna.shape)
                    .frame(height: 56 * scale)
                    .accessibilityHidden(true)
                if let word = dna.shapeWord {
                    Text(word)
                        .font(Velvet.Font.medium(13 * scale, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                }
            }
        }
    }

    private static func row(_ title: String, _ value: String, _ scale: CGFloat) -> some View {
        HStack {
            Text(title)
                .font(Velvet.Font.medium(14 * scale, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
            Spacer()
            Text(value)
                .font(Velvet.Font.semibold(15 * scale, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
        }
        .accessibilityElement(children: .combine)
    }
}

// Small energy bars, one per value (0...1).
private struct ShapeBars: View {
    let values: [Double]

    var body: some View {
        GeometryReader { proxy in
            let count = max(values.count, 1)
            let gap: CGFloat = 2
            let width = max((proxy.size.width - gap * CGFloat(count - 1)) / CGFloat(count), 1)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    let level = CGFloat(min(max(value, 0), 1))
                    RoundedRectangle(cornerRadius: width / 2)
                        .fill(Velvet.Color.primary)
                        .frame(width: width, height: max(proxy.size.height * level, 3))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}

// The share picture: "Song DNA" and the rows.
struct SongDNAShareCard: View {
    let dna: SongDNA
    let size: CGSize

    var body: some View {
        ZStack {
            LinearGradient(colors: [Velvet.Color.primary.opacity(0.6), Velvet.Color.groundFoot],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 60) {
                Text("Song DNA")
                    .font(Velvet.Font.serif(96, relativeTo: .largeTitle))
                    .foregroundColor(Velvet.Color.text)
                SongDNACard.rows(dna, small: false)
                Spacer(minLength: 0)
                Text("Gufy")
                    .font(Velvet.Font.bold(30, relativeTo: .title3))
                    .tracking(6)
                    .foregroundColor(Velvet.Color.text.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 90)
            .padding(.top, 160)
            .padding(.bottom, 90)
        }
        .frame(width: size.width, height: size.height)
    }
}
