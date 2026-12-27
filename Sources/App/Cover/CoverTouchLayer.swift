import SwiftUI
import UIKit

// The invisible layer over the Now Playing cover that takes the finger:
// double-tap = like, hold = menu, pinch = full size, swipe sideways = next / previous song. It never draws the cover itself.
// `busy` is true while two fingers are pinching, so the page does not pull down.
struct CoverTouchLayer: View {
    let track: Track
    let accent: Color
    @Binding var busy: Bool
    @Binding var feelBeat: Bool
    @Binding var shift: CGFloat      // how far the cover is pushed sideways (the page draws the cover with it)
    let open: (CoverChoice) -> Void

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @GestureState private var pinching = false     // goes back to false also when a pinch is cancelled
    @State private var pinchOpened = false         // the viewer was already opened by this pinch
    @State private var heartPop = 0                // 0 = no heart; each double tap gives a new number
    @State private var heartTask: Task<Void, Never>?
    @State private var tick = 0
    @GestureState private var dragging = false     // goes back to false also when a drag is cancelled
    @State private var dragDecided = false         // the drag's first moves have been looked at
    @State private var dragSideways = false        // this drag is a sideways one (so it may skip)
    @State private var skipping = false            // the slide-out / slide-in is running
    @State private var message: String?
    @State private var messageTask: Task<Void, Never>?

    // Pages the menu may go to; entries with no match in the library are hidden.
    // Looked up once per song (it searches the whole library), not on every redraw.
    @State private var albumID: String?
    @State private var artistName: String?

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .onChange(of: "\(track.id)|\(model.index.tracks.count)", initial: true) {
                albumID = CoverRoutes.albumID(for: track, albums: model.index.albums)
                artistName = CoverRoutes.artistName(for: track, artists: model.index.artists)
            }
            .onTapGesture(count: 2) { doubleTap() }
            .simultaneousGesture(pinch)
            .simultaneousGesture(swipe)
            .onChange(of: dragging) { _, now in
                guard !now else { return }
                // A cancelled drag (the hold menu opened) never calls onEnded: put the cover back.
                Task { @MainActor in
                    guard !dragging, !skipping, shift != 0 else { return }
                    dragDecided = false
                    dragSideways = false
                    springBack()
                }
            }
            .onChange(of: pinching) { _, now in
                busy = now
                if !now { pinchOpened = false }
            }
            .contextMenu(menuItems: { menu }, preview: { stillCover })
            .overlay { heart }
            .overlay(alignment: .bottom) { messageLine }
            .controlHaptic(trigger: tick)
            .onChange(of: listening.likeMessage) { _, text in showMessage(text) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cover of \(track.album), \(track.artist)")
            .accessibilityHint("Shows the cover full size")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("nowPlayingCover")
            .accessibilityAction { open(.fullSize) }
            .accessibilityActions {
                Button("Next song") { change(.next) }
                Button("Previous song") { change(.previous) }
                Button("Like") { like() }
                if albumID != nil { Button("Go to album") { goToAlbum() } }
                if artistName != nil { Button("Go to artist") { goToArtist() } }
                Button("Song info") { open(.songInfo) }
                Button("Share") { open(.share) }
                Button("Full size") { open(.fullSize) }
                Button(feelBeat ? "Turn off Feel the beat" : "Turn on Feel the beat") { feelBeat.toggle() }
            }
    }

    // MARK: pinch

    // Opens the full-size viewer once, when the fingers have spread 12% or more.
    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, state, _ in state = true }
            .onChanged { value in
                if value.magnification > 1.12 && !pinchOpened {
                    pinchOpened = true
                    open(.fullSize)
                }
            }
    }

    // MARK: swipe

    // Sideways drag: the cover follows a little; far enough (see CoverSwipeRules) skips the song.
    // Mostly-vertical drags are left alone for the pull-down to close.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                if !dragDecided {
                    dragDecided = true
                    dragSideways = abs(value.translation.width) > abs(value.translation.height)
                }
                guard dragSideways, !pinching, !skipping else { return }
                shift = CoverSwipeRules.follow(dx: value.translation.width)
            }
            .onEnded { value in
                let wasSideways = dragSideways
                dragDecided = false
                dragSideways = false
                guard wasSideways, !skipping else { return }
                // The hold menu cancels the drag by itself, so it is never open here.
                let verdict = CoverSwipeRules.decide(
                    dx: value.translation.width, dy: value.translation.height,
                    predictedDx: value.predictedEndTranslation.width, pinching: pinching, menuOpen: false)
                if verdict == .none { springBack() } else { skip(verdict) }
            }
    }

    private func springBack() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75)) { shift = 0 }
    }

    // Slides the cover out, changes the song, then the new cover comes in from the other side.
    private func skip(_ direction: CoverSwipe) {
        skipping = true
        let out: CGFloat = direction == .next ? -1 : 1
        if reduceMotion {
            shift = 0
            change(direction)
            skipping = false
            return
        }
        withAnimation(.easeIn(duration: 0.15)) { shift = out * 420 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            change(direction)
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { shift = -out * 420 }
            try? await Task.sleep(nanoseconds: 40_000_000)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { shift = 0 }
            skipping = false
        }
    }

    private func change(_ direction: CoverSwipe) {
        tick += 1
        if direction == .next { player.next() } else { player.previous() }
    }

    // MARK: menu

    @ViewBuilder
    private var menu: some View {
        if let id = albumID {
            Button(action: { router.pending = .album(id) }) {
                Label("Go to album", systemImage: "square.stack")
            }
        }
        if let name = artistName {
            Button(action: { router.pending = .artist(name) }) {
                Label("Go to artist", systemImage: "music.mic")
            }
        }
        SuggestMenuItems(track: track)
        Button(action: { open(.songInfo) }) {
            Label("Song info", systemImage: "info.circle")
        }
        Button(action: { open(.share) }) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        Button(action: { open(.fullSize) }) {
            Label("Full size", systemImage: "arrow.up.left.and.arrow.down.right")
        }
        Toggle(isOn: $feelBeat) {
            Label("Feel the beat", systemImage: "waveform.path")
        }
    }

    // The menu's preview: a still cover, never the moving one.
    // iOS shows the preview outside this page, so it has to be given AppModel itself (it crashed without).
    private var stillCover: some View {
        CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: 0)
            .frame(width: 300, height: 300)
            .environmentObject(model)
    }

    private func goToAlbum() {
        if let id = albumID { router.pending = .album(id) }
    }

    private func goToArtist() {
        if let name = artistName { router.pending = .artist(name) }
    }

    // MARK: like

    // Double tap: only ever likes. A second one just pops the heart again.
    private func doubleTap() {
        like()
    }

    private func like() {
        listening.likeIfNeeded(track)
        tick += 1
        popHeart()
    }

    private func popHeart() {
        heartTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.55)) {
            heartPop += 1
        }
        heartTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) { heartPop = 0 }
        }
    }

    // The big heart over the art. With Reduce Motion it only fades.
    @ViewBuilder
    private var heart: some View {
        if heartPop > 0 {
            Image(systemName: "heart.fill")
                .font(.system(size: 96, weight: .bold))
                .foregroundColor(accent)
                .shadow(color: .black.opacity(0.35), radius: 12)
                .id(heartPop)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: message

    // "Could not save that rating." for a few seconds, over the lower part of the cover.
    @ViewBuilder
    private var messageLine: some View {
        if let message = message {
            Text(message)
                .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.65)))
                .padding(.bottom, 60)
                .transition(.opacity)
                .allowsHitTesting(false)
                .accessibilityIdentifier("coverLikeMessage")
        }
    }

    private func showMessage(_ text: String?) {
        guard let text = text else { return }
        messageTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { message = text }
        UIAccessibility.post(notification: .announcement, argument: text)
        messageTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { message = nil }
        }
    }
}
