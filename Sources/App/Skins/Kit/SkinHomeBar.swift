import SwiftUI

// Shared bits for the chrome a skin draws on its own Home screen (the app's tab bar and mini player step aside
// there). Each skin keeps its own look (font, colours, shape) and passes it in; the controls and their ids
// are the same everywhere:
//   skinTab.home, skinTab.library, skinTab.search   the Home / Library / Search row
//   skinHomeMiniOpen                                 the mini-player's hit area (opens Now Playing)
//   skinHomePlayPause                                the mini-player's play/pause button
//   skinShelf                                        the AR album shelf button
//   skinMadeForYou                                   the "Made for you" button, beside the shelf button

/// The Home / Library / Search row. Home is the current page and does nothing.
struct SkinHomeTabRow: View {
    let model: HomeScreenModel
    var font: Font = .system(size: 12)
    var on: Color = .white
    var off: Color = .white.opacity(0.65)
    /// nil = the three items share the width; a number = fixed width each.
    var itemWidth: CGFloat? = nil

    var body: some View {
        HStack(spacing: 2) {
            item("house.fill", "Home", id: "skinTab.home", selected: true, action: {})
            item("square.stack", "Library", id: "skinTab.library", selected: false, action: model.openLibrary)
            item("magnifyingglass", "Search", id: "skinTab.search", selected: false, action: model.openSearch)
        }
    }

    private func item(_ icon: String, _ title: String, id: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                // same height for every symbol, so the three labels sit on one line
                Image(systemName: icon).font(.system(size: 18)).frame(height: 24)
                Text(title).font(font).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? on : off)
            .frame(maxWidth: itemWidth == nil ? .infinity : nil)
            .frame(width: itemWidth, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// Opens the AR album shelf. Each look draws its own label; the action, id and 44 pt target are shared.
struct SkinShelfButton<Label: View>: View {
    let model: HomeScreenModel
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: model.openShelf) {
            label().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Album shelf")
        .accessibilityIdentifier("skinShelf")
    }
}

/// Opens the "Made for you" page. Sits beside the shelf button, with the same label style.
struct SkinMadeForYouButton<Label: View>: View {
    let model: HomeScreenModel
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: model.openMadeForYou) {
            label().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Made for you")
        .accessibilityIdentifier("skinMadeForYou")
    }
}

/// The mini-player's tappable part (cover and titles): opens Now Playing.
struct SkinHomeMiniOpen<Content: View>: View {
    let model: HomeScreenModel
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: model.openNowPlaying) {
            content().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Now Playing")
        .accessibilityIdentifier("skinHomeMiniOpen")
    }
}

/// The mini-player's play/pause button.
struct SkinHomePlayPause: View {
    let model: HomeScreenModel
    var color: Color = .white
    var size: CGFloat = 22

    var body: some View {
        Button(action: model.playPause) {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
        .accessibilityIdentifier("skinHomePlayPause")
    }
}
