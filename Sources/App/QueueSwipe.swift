import SwiftUI

// "Play next" and "Play last" for one song, with an Undo offer.
@MainActor
enum QueueActions {
    static func playNext(_ track: Track, player: PlayerModel) {
        let ids = player.playNext([track])
        UndoCenter.shared.offer("Playing next") { player.removeFromQueue(ids: ids) }
    }

    static func playLast(_ track: Track, player: PlayerModel) {
        let ids = player.playLast([track])
        UndoCenter.shared.offer("Added to the end") { player.removeFromQueue(ids: ids) }
    }
}

// The long-press menu of a song row: Like, Start radio and the two queue items.
private struct TrackMenu: ViewModifier {
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @EnvironmentObject private var player: PlayerModel
    let track: Track
    @State private var sharing: Track?
    @State private var addingToPlaylist = false

    func body(content: Content) -> some View {
        content.sheet(item: $sharing) { SongShareSheet(track: $0) }
        .sheet(isPresented: $addingToPlaylist) { AddToPlaylistSheet(tracks: [track]) }
        .contextMenu {
            Button(action: { QueueActions.playNext(track, player: player) }) {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            if player.canMixIntoNow {
                Button(action: { player.mixIntoNow(track) }) {
                    Label("Mix into this now", systemImage: "wand.and.stars")
                }
                .accessibilityIdentifier("mixIntoNowMenuItem")
            }
            Button(action: { QueueActions.playLast(track, player: player) }) {
                Label("Play last", systemImage: "text.line.last.and.arrowtriangle.forward")
            }
            Button(action: { listening.toggleLike(track) }) {
                Label(listening.isLiked(track) ? "Unlike" : "Like",
                      systemImage: listening.isLiked(track) ? "heart.slash" : "heart")
            }
            if mixes.radioAvailable {
                Button(action: { Task { await mixes.startRadio(from: track, player: player) } }) {
                    Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                }
            }
            Button(action: { addingToPlaylist = true }) {
                Label("Add to playlist", systemImage: "text.badge.plus")
            }
            .accessibilityIdentifier("addToPlaylist")
            TraitsMenuItems(track: track)
            SuggestMenuItems(track: track)
            Button(action: { sharing = track }) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}

// Swipe actions for a row inside a List (the system draws them; a full swipe is Play next).
private struct ListQueueSwipe: ViewModifier {
    @EnvironmentObject private var player: PlayerModel
    let track: Track
    @State private var addingToPlaylist = false

    func body(content: Content) -> some View {
        content
        .sheet(isPresented: $addingToPlaylist) { AddToPlaylistSheet(tracks: [track]) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: { addingToPlaylist = true }) {
                Label("Add to playlist", systemImage: "text.badge.plus")
            }
            .tint(.orange)
            .accessibilityIdentifier("addToPlaylistSwipe")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: { QueueActions.playNext(track, player: player) }) {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .tint(.indigo)
            .accessibilityIdentifier("playNextButton")
            if player.canMixIntoNow {
                Button(action: { player.mixIntoNow(track) }) {
                    Label("Mix into this now", systemImage: "wand.and.stars")
                }
                .tint(.purple)
                .accessibilityIdentifier("mixIntoNowButton")
            }
            Button(action: { QueueActions.playLast(track, player: player) }) {
                Label("Play last", systemImage: "text.line.last.and.arrowtriangle.forward")
            }
            .tint(.teal)
            .accessibilityIdentifier("playLastButton")
        }
    }
}

// The same swipe for rows that sit in a ScrollView (no List): drag right to reveal two buttons;
// drag a long way to do Play next at once. Mostly-vertical drags are left to the scrolling.
private struct DragQueueSwipe: ViewModifier {
    @EnvironmentObject private var player: PlayerModel
    let track: Track
    @State private var offset: CGFloat = 0
    @State private var startOffset: CGFloat = 0
    @State private var isOpen = false

    // Two buttons, or three when "Mix into this now" is offered.
    private var openWidth: CGFloat { player.canMixIntoNow ? 264 : 176 }
    private var fullSwipe: CGFloat { openWidth + 84 }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), fullSwipe + 60)
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) {
            offset = 0
            isOpen = false
        }
    }

    private func actionButton(_ title: String, _ symbol: String, _ id: String, _ colour: Color,
                              _ action: @escaping () -> Void) -> some View {
        Button(action: {
            action()
            close()
        }) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                Text(title).font(Velvet.Font.medium(11, relativeTo: .caption)).lineLimit(1)
            }
            .foregroundColor(.white)
            .frame(width: openWidth / (player.canMixIntoNow ? 3 : 2), height: 56)
            .frame(maxHeight: .infinity)
            .background(colour)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    func body(content: Content) -> some View {
        ZStack(alignment: .leading) {
            if offset > 0 {
                HStack(spacing: 0) {
                    actionButton("Play next", "text.line.first.and.arrowtriangle.forward", "playNextButton", .indigo) {
                        QueueActions.playNext(track, player: player)
                    }
                    if player.canMixIntoNow {
                        actionButton("Mix now", "wand.and.stars", "mixIntoNowButton", .purple) {
                            player.mixIntoNow(track)
                        }
                    }
                    actionButton("Play last", "text.line.last.and.arrowtriangle.forward", "playLastButton", .teal) {
                        QueueActions.playLast(track, player: player)
                    }
                }
                .frame(width: offset, alignment: .leading)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous))
            }
            content
                .overlay {
                    // While open, a tap on the row only closes it.
                    if isOpen {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                    }
                }
                .offset(x: offset)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    let across = value.translation.width
                    let down = value.translation.height
                    // Only follow a clearly sideways drag; up and down belongs to the scrolling.
                    if offset == 0 && !isOpen && abs(across) < abs(down) * 1.5 { return }
                    offset = clamp(startOffset + across)
                }
                .onEnded { value in
                    let final = clamp(startOffset + value.translation.width)
                    if final > fullSwipe {
                        QueueActions.playNext(track, player: player)
                        close()
                    } else if final > openWidth * 0.5 {
                        withAnimation(.easeOut(duration: 0.2)) {
                            offset = openWidth
                            isOpen = true
                        }
                    } else {
                        close()
                    }
                    startOffset = isOpen ? openWidth : 0
                }
        )
    }
}

extension View {
    func trackMenu(for track: Track) -> some View {
        modifier(TrackMenu(track: track))
    }

    func listQueueSwipe(for track: Track) -> some View {
        modifier(ListQueueSwipe(track: track))
    }

    func dragQueueSwipe(for track: Track) -> some View {
        modifier(DragQueueSwipe(track: track))
    }
}
