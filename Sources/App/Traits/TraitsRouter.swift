import SwiftUI

// Opens the two Batch 5 pages from anywhere (a song's long-press menu, Home): the pages are shown
// from one place (`traitsSheets()` on the main tab view), so a menu only has to say what it wants.
@MainActor
final class TraitsRouter: ObservableObject {
    static let shared = TraitsRouter()

    struct SetRequest: Identifiable {
        let id = UUID()
        let seed: Track?     // nil: start from the song playing now
    }

    @Published var setRequest: SetRequest?
    @Published var similarSeed: Track?
}

private struct TraitsSheets: ViewModifier {
    @ObservedObject private var router = TraitsRouter.shared

    func body(content: Content) -> some View {
        content
            .sheet(item: $router.setRequest) { request in
                BuildSetSheet(startSeed: request.seed)
            }
            .sheet(item: $router.similarSeed) { track in
                SimilarView(seed: track)
            }
    }
}

extension View {
    // Put once on the main tab view.
    func traitsSheets() -> some View {
        modifier(TraitsSheets())
    }
}

// The two items on a song's long-press menu: Build a set from this song, More like this.
struct TraitsMenuItems: View {
    let track: Track

    var body: some View {
        Button(action: { TraitsRouter.shared.setRequest = TraitsRouter.SetRequest(seed: track) }) {
            Label("Build a set from this song", systemImage: "waveform.path")
        }
        .accessibilityIdentifier("buildSetFromSong")
        Button(action: { TraitsRouter.shared.similarSeed = track }) {
            Label("More like this", systemImage: "sparkles")
        }
        .accessibilityIdentifier("moreLikeThisItem")
    }
}

// Home: "Build a set".
struct BuildSetEntry: View {
    var body: some View {
        Button(action: { TraitsRouter.shared.setRequest = TraitsRouter.SetRequest(seed: nil) }) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path")
                    .font(.title3)
                    .foregroundColor(Velvet.Color.muted)
                Text("Build a set")
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .velvetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("buildSetEntry")
    }
}
