import SwiftUI
import UIKit

// Shared pieces of the rich pages: tinted hero cards, pill buttons, tags, a back pill
// and card-style song rows that work outside a List. Nothing here animates by itself.

extension Track {
    // The id of the album this song belongs to (same rule as LibraryIndex.groupAlbums).
    var albumID: String { albumKey.isEmpty ? "\(artist)|\(album)" : albumKey }
}

// The hero card's ground: the cover's colour fading across a soft glass card (radius 32).
struct HeroBackground: View {
    let tint: RGBColor?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Velvet.Shape.hero, style: .continuous)
        let colour = tint.map { Velvet.Color.from($0) } ?? Velvet.Color.primary
        shape
            .fill(Velvet.Color.card)
            .overlay(
                shape.fill(LinearGradient(
                    colors: [colour.opacity(tint == nil ? 0.10 : 0.46), colour.opacity(0.10)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(shape.stroke(colour.opacity(tint == nil ? 0.10 : 0.30), lineWidth: 1))
    }
}

// A pill button: filled (light fill, dark text) or glass (secondary).
struct VelvetPillStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Velvet.Font.bold(15, relativeTo: .subheadline))
            .foregroundColor(filled ? Velvet.Color.ink : Velvet.Color.text)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .modifier(PillBackground(filled: filled))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct PillBackground: ViewModifier {
    let filled: Bool
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        if filled {
            content.background(Capsule().fill(Velvet.Color.text))
        } else if still {
            // Saver or Low Power Mode: a solid pill, no glass.
            content
                .background(Capsule().fill(Velvet.Color.bar))
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
        } else if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .capsule).fxMarker(.blur)
        } else {
            content
                .background(Capsule().fill(Color.white.opacity(0.10)))
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
        }
    }
}

// A small caps tag: 22 tall, 9 side padding, pill.
struct VelvetTag: View {
    let text: String
    var icon: String? = nil
    var highlighted = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
            }
            Text(text.uppercased()).lineLimit(1)
        }
        .font(Velvet.Font.caps)
        .foregroundColor(highlighted ? Velvet.Color.ink : Velvet.Color.text)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(highlighted ? Velvet.Color.text : Color.white.opacity(0.08)))
    }
}

// A shelf or section heading in the serif face.
struct VelvetSectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Velvet.Font.shelfTitle)
            .foregroundColor(Velvet.Color.text)
            .padding(.horizontal, 20)
    }
}

// A glass pill that goes back one page (the system back button is hidden on the rich pages).
struct VelvetBackPill: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button(action: { dismiss() }) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                Text("Back")
            }
        }
        .buttonStyle(VelvetPillStyle(filled: false))
        .accessibilityIdentifier("backPill")
    }
}

// Hiding the system back button turns off the edge swipe; this puts it back.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return viewControllers.count > 1
    }
}

// A song as a card row (for pages that are not a List): number or small cover, title,
// artist, length. The current song gets a 3 pt accent bar and an accent line at 0.35.
struct CardTrackRow: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    let queue: [Track]
    let index: Int
    var showNumber = false
    var numberByPosition = false   // mixes and playlists: number rows 1, 2, 3 instead of the album track number
    var accent: Color = Velvet.Color.primary
    var showPlays = false

    var body: some View {
        if queue.indices.contains(index) {
            let track = queue[index]
            let current = player.currentTrack?.key == track.key
            let shape = RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
            Button(action: { player.play(tracks: queue, from: index) }) {
                HStack {
                    TrackRow(track: track, showNumber: showNumber, position: numberByPosition ? index + 1 : nil, plays: showPlays ? listening.playCount(track) : 0)
                    if current {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(accent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    shape.fill(Color.white.opacity(current ? 0.075 : 0.045))
                        .overlay(shape.stroke(current ? accent.opacity(0.35) : Velvet.Color.rule, lineWidth: 1))
                )
                .overlay(alignment: .leading) {
                    if current {
                        Capsule().fill(accent).frame(width: 3).padding(.vertical, 10).padding(.leading, 5)
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trackRow")
            .trackMenu(for: track)
            .dragQueueSwipe(for: track)
        }
    }
}
