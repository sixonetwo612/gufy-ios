import SwiftUI

// Close a full-screen page by pulling it down, like the pages in Apple's own apps.
// The page follows the finger. Past a quarter of the screen height, or on a quick downward
// flick, it closes; otherwise it springs back. There is no handle or hint on purpose.
//
// - `blocked`: set to true by something inside (the song bar, a pinch on the cover) while it is
//   being used, so that does not close the page. Also counts when it turns true mid-drag.
// - `startZone`: when set, only a drag that starts this close to the top of the page counts
//   (for pages that scroll, so scrolling never closes them).
// VoiceOver users close the page with the "escape" gesture (two-finger Z), which calls `close`.
struct PullDownToClose: ViewModifier {
    let close: () -> Void
    var blocked: Binding<Bool> = .constant(false)
    var startZone: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var following = false      // true while this drag moves the page
    @State private var decided = false        // the drag's first moves have been looked at
    @State private var height: CGFloat = 800
    @GestureState private var touching = false   // goes back to false also when iOS cancels the drag

    func body(content: Content) -> some View {
        content
            .offset(y: pull)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { height = max(proxy.size.height, 1) }
                    .onChange(of: proxy.size.height) { _, new in height = max(new, 1) }
            })
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { value in
                        if !decided {
                            decided = true
                            let down = value.translation.height > abs(value.translation.width)
                            let inZone = startZone.map { value.startLocation.y <= $0 } ?? true
                            following = down && inZone && !blocked.wrappedValue
                        }
                        if following && blocked.wrappedValue {
                            following = false
                            springBack()
                        }
                        if following { pull = max(0, value.translation.height) }
                    }
                    .onEnded { value in
                        defer { decided = false; following = false }
                        guard following else { return }
                        let flick = value.predictedEndTranslation.height - value.translation.height > 250
                        if value.translation.height > height * 0.25 || (flick && value.translation.height > 40) {
                            close()
                        } else {
                            springBack()
                        }
                    }
            )
            .onChange(of: touching) { _, now in
                guard !now else { return }
                // A cancelled drag (the cover's menu opened, a call came in) never calls onEnded.
                // After a normal end `decided` is already false by the time this runs.
                Task { @MainActor in
                    guard decided, !touching else { return }
                    decided = false
                    following = false
                    springBack()
                }
            }
            .accessibilityAction(.escape) { close() }
    }

    private func springBack() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) { pull = 0 }
    }
}

extension View {
    func pullDownToClose(blocked: Binding<Bool> = .constant(false), startZone: CGFloat? = nil,
                         close: @escaping () -> Void) -> some View {
        modifier(PullDownToClose(close: close, blocked: blocked, startZone: startZone))
    }
}
