import SwiftUI
import AVKit

// The system's own output picker (AirPlay, Bluetooth, speakers), drawn as one of the small
// icons in the Now Playing row. The system lights it up in `active` while the sound goes to
// something other than the phone, so it needs no listener or timer of ours.
struct AirPlayButton: UIViewRepresentable {
    var idle: UIColor = UIColor(Velvet.Color.muted)
    var active: UIColor = UIColor(Velvet.Color.primary)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        picker.isAccessibilityElement = true
        picker.accessibilityLabel = "Audio output"
        picker.accessibilityIdentifier = "airPlayButton"
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.tintColor = idle
        picker.activeTintColor = active
    }
}
