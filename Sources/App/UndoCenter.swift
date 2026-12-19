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
    private var hideTask: Task<Void, Never>?

    func offer(_ message: String, undo: @escaping () -> Void) {
        hideTask?.cancel()
        let offer = Offer(message: message, undo: undo)
        current = offer
        let offerID = offer.id
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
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
    @ObservedObject private var center = UndoCenter.shared
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let offer = center.current {
                    HStack(spacing: 14) {
                        Text(offer.message)
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                            .lineLimit(1)
                        Button("Undo") { center.undoNow() }
                            .font(Velvet.Font.bold(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.primary)
                            .accessibilityIdentifier("undoButton")
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Velvet.isFlat || still ? AnyShapeStyle(Velvet.Color.bar) : AnyShapeStyle(.regularMaterial)))
                    .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(offer.id)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("undoBanner")
                }
            }
            .animation(.easeInOut(duration: 0.25), value: center.current?.id)
    }
}

extension View {
    // Shows the shared Undo banner near the bottom of this screen.
    func undoBanner() -> some View {
        modifier(UndoBannerModifier())
    }
}
