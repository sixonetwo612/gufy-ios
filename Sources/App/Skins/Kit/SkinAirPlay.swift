import SwiftUI

/// AirPlay, opposite the heart. In a thumbnail it is only the picture of the button.
struct SkinAirPlay: View {
    let accent: Color
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        Group {
            if thumbnail {
                Image(systemName: "airplayaudio").font(.system(size: 20)).foregroundStyle(.white)
            } else {
                AirPlayButton(idle: .white, active: UIColor(accent))
            }
        }
        .frame(width: 44, height: 44)
    }
}
