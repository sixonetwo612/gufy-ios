import SwiftUI

// A small "Undo" banner. Anyone can call `UndoCenter.shared.offer(...)`; the banner shows for
// 4 seconds, a new offer replaces the old one. One sleeping task per banner, no repeating timer.
@MainActor
final class UndoCenter: ObservableObject {
    static let shared = UndoCenter()

    struct Offer {
        let id = UUID()
        let message: String
        let undo: () -> Void
    }

    @Published private(set) var current: Offer?
    // Set while the queue sheet is open: it shows the banner itself, so Now Playing must not.
    @Published var queueOpen = false
    // The same for the More sheet.
    @Published var moreOpen = false
    private var hideTask: Task<Void, Never>?
    // Tests can ask for a longer banner (launch argument `-UndoSeconds 20`).
    private let seconds: Int = {
        let asked = UserDefaults.standard.integer(forKey: "UndoSeconds")
        return asked > 0 ? asked : 4
    }()

    func offer(_ message: String, undo: @escaping () -> Void) {
        hideTask?.cancel()
        let offer = Offer(message: message, undo: undo)
        current = offer
        let offerID = offer.id
        hideTask = Task { [weak self, seconds] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, let self = self, self.current?.id == offerID {
                self.current = nil
            }
        }
    }

    // The Undo button: hide the banner and run the undo.
    func undoNow() {
        guard let offer = current else { return }
        hideTask?.cancel()
        current = nil
        offer.undo()
    }
}

private struct UndoBannerModifier: ViewModifier {
    // Now Playing shows it at the top, clear of the play controls.
    var onNowPlaying = false
    @ObservedObject private var center = UndoCenter.shared
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        content
            .overlay(alignment: onNowPlaying ? .top : .bottom) {
                if let offer = center.current, !(onNowPlaying && (center.queueOpen || center.moreOpen)) {
                    HStack(spacing: 14) {
                        Text(offer.message)
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Button("Undo") { center.undoNow() }
                            .fixedSize()
                            .font(Velvet.Font.bold(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.primary)
                            .accessibilityIdentifier("undoButton")
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Velvet.isFlat || still ? AnyShapeStyle(Velvet.Color.bar) : AnyShapeStyle(.regularMaterial)))
                    .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
                    // At the top: between the close and More buttons, under the status bar.
                    .padding(.horizontal, onNowPlaying ? 60 : 0)
                    .padding(.top, onNowPlaying ? Self.topInset + 4 : 0)
                    .padding(.bottom, onNowPlaying ? 0 : 12)
                    .dynamicTypeSize(...(onNowPlaying ? DynamicTypeSize.xxxLarge : .accessibility5))
                    .transition(.move(edge: onNowPlaying ? .top : .bottom).combined(with: .opacity))
                    .id(offer.id)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(onNowPlaying ? "nowPlayingUndoBanner" : "undoBanner")
                }
            }
            .animation(onNowPlaying && still ? nil : .easeInOut(duration: 0.25), value: center.current?.id)
    }

    // Now Playing is laid out edge to edge, so the status bar's height is read from the window.
    private static var topInset: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.keyWindow?.safeAreaInsets.top ?? 0
    }
}

extension View {
    // Shows the shared Undo banner near the bottom of this screen.
    func undoBanner() -> some View {
        modifier(UndoBannerModifier())
    }

    // The same banner for Now Playing (classic and every look).
    func nowPlayingUndoBanner() -> some View {
        modifier(UndoBannerModifier(onNowPlaying: true))
    }
}
