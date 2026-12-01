import SwiftUI

// Settings > Equalizer: on/off, presets, 10 band sliders, preamp, AutoEQ headphone search.
// TODO(eq): the full page.
struct EqualizerView: View {
    @EnvironmentObject private var equalizer: EqualizerModel

    var body: some View {
        List {
            Text(equalizer.summary)
        }
        .navigationTitle("Equalizer")
    }
}
