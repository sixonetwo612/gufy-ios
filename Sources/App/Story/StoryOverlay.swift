import SwiftUI

// Batch 9e (Album story mode): the card over Now Playing when a story song starts.
// Its body can be empty: VStack, not Group.
struct StoryOverlay: View {
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var story = StoryModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let card = story.card {
                cardView(card)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: story.card)
    }

    private func cardView(_ card: StoryCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.heading)
                .font(Velvet.Font.bold(11, relativeTo: .caption))
                .textCase(.uppercase)
                .foregroundColor(Velvet.Color.muted)
            Text(card.title)
                .font(Velvet.Font.semibold(16, relativeTo: .headline))
                .foregroundColor(Velvet.Color.text)
                .lineLimit(1)
            ForEach(card.facts, id: \.self) { fact in
                Text(fact)
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.text.opacity(0.85))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(background(card))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .contentShape(Rectangle())
        .onTapGesture { story.hideCard() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Hides this card")
        .accessibilityIdentifier("storyCard")
    }

    // The era picture, softened and darkened so the words stay readable.
    private func background(_ card: StoryCard) -> some View {
        ZStack {
            Rectangle().fill(Color.black.opacity(0.55))
            if let text = card.pictureURL, let url = URL(string: text) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill().opacity(0.35).blur(radius: 6)
                    }
                }
            }
        }
        .background(.ultraThinMaterial)
    }
}
