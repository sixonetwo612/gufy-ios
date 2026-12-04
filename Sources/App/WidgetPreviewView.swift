import SwiftUI

// A page that draws every widget and the Live Activity with made-up music, so they can be
// checked (and screenshotted in CI) without installing the widgets. Opened from Settings.
struct WidgetPreviewView: View {
    private let snapshot = WidgetSnapshot.sample

    private var state: GufyActivityAttributes.ContentState {
        let song = snapshot.current
        return GufyActivityAttributes.ContentState(
            title: song?.title ?? "", artist: song?.artist ?? "", coverFile: nil, tint: song?.tint,
            isPlaying: true, elapsed: 70, duration: 214, start: Date().addingTimeInterval(-70))
    }

    // A widget-shaped box: the same background the real widget gets.
    private func box<Content: View>(width: CGFloat, height: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(width: width, height: height)
            .background(WidgetBackground(tint: snapshot.current?.tint))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Small").font(.caption).foregroundColor(.secondary)
                box(width: 158, height: 158) { NowPlayingSmallView(snapshot: snapshot, folder: nil) }
                Text("StandBy").font(.caption).foregroundColor(.secondary)
                NowPlayingStandByView(snapshot: snapshot, folder: nil)
                    .padding(16)
                    .frame(width: 158, height: 158)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                Text("Medium").font(.caption).foregroundColor(.secondary)
                box(width: 338, height: 158) { NowPlayingMediumView(snapshot: snapshot, folder: nil) }
                Text("Large").font(.caption).foregroundColor(.secondary)
                    .accessibilityIdentifier("widgetLargeHeading")
                box(width: 338, height: 354) { NowPlayingLargeView(snapshot: snapshot, folder: nil) }
                Text("Lock screen").font(.caption).foregroundColor(.secondary)
                HStack(spacing: 14) {
                    LockRectangularView(snapshot: snapshot)
                        .frame(width: 160, height: 60)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.15)))
                    LockCircularView()
                        .frame(width: 60, height: 60)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                }
                Text("Live Activity").font(.caption).foregroundColor(.secondary)
                LiveActivityBannerView(state: state, folder: nil)
                    .frame(width: 358)
                    .background(WidgetBackground(tint: state.tint))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .padding(16)
        }
        .navigationTitle("Widget preview")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("widgetPreview")
    }
}
