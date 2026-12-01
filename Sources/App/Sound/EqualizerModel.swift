import AVFoundation

// Phase 6 part A contract: the equalizer (10 bands, presets, AutoEQ headphone profiles).
// The names and signatures below are fixed; the bodies are filled in by the "eq" builder.
// When the EQ is off, songs get no audio mix at all, so it costs nothing.
@MainActor
final class EqualizerModel: ObservableObject {
    // The small line under "Equalizer" in Settings.
    // Examples: "Off", "Bass boost", "Custom", "Sennheiser HD 650".
    @Published private(set) var summary: String = "Off"

    init() {
        // TODO(eq): load the saved settings.
    }

    // PlayerModel calls this once for every AVPlayerItem it makes. When the EQ is on it gives the
    // item an audio mix that runs the EQ; when off it leaves the item alone.
    func attach(to item: AVPlayerItem) {
        // TODO(eq)
    }
}
