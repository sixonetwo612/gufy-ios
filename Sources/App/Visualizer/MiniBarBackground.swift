import SwiftUI

// The mini player bar's background: the frosted glass it always had, or pure black (for OLED screens),
// chosen in Settings > Mini player edge > Bar look.
struct MiniBarBackground: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    @Environment(\.stillLook) private var still

    var body: some View {
        if still {
            // Saver or Low Power Mode: a solid bar, no frosted glass.
            Capsule()
                .fill(Velvet.Color.bar)
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
        } else if Velvet.isFlat {
            // Flat look: a plain bar with a thin line, no blur.
            Capsule()
                .fill(Velvet.Color.bar)
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
        } else if edgeViz.settings.barLook == .black {
            Capsule()
                .fill(Color.black)
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Velvet.Color.bar.opacity(0.62)))
                .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
                .fxMarker(.blur)
        }
    }
}
