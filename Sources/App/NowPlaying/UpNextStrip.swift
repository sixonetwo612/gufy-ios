import SwiftUI

// A sideways strip of the next songs (up to 8) under the Now Playing controls. Tap one to play it.
struct UpNextStrip: View {
    @EnvironmentObject private var player: PlayerModel

    static let limit = 8

    var body: some View {
        let items = Array(player.queue.upcoming.prefix(Self.limit))
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        Button { player.jump(toQueueID: item.id) } label: {
                            VStack(spacing: 4) {
                                CoverView(thumb: item.track.thumb, title: item.track.album, pixels: 120, corner: 6)
                                    .frame(width: 44, height: 44)
                                Text(item.track.title)
                                    .font(Velvet.Font.medium(11, relativeTo: .caption2))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                                    .frame(width: 64)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Up next: \(item.track.title) by \(item.track.artist)")
                        .accessibilityHint("Plays this song now")
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 66)
            .accessibilityIdentifier("upNextStrip")
        }
    }
}
