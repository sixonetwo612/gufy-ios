import SwiftUI
import WidgetKit

// Batch 8 (B2): the big home screen widget (systemLarge): cover, controls, the next 3 songs
// (WidgetSnapshot.upNext). Reads the same shared snapshot as the Now Playing widget.
struct GufyBigHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.bigHome, provider: NowPlayingProvider()) { entry in
            // TODO(B2): the real big layout.
            NowPlayingEntryView(entry: entry)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Gufy big player")
        .description("The song playing now, the controls and what plays next.")
        .supportedFamilies([.systemLarge])
    }
}
