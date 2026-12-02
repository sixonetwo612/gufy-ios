import SwiftUI

// The karaoke controls: Normal / Karaoke / Voice only, the voice level (Karaoke only) and one
// status line. Opened from Now Playing ("music.mic").
struct KaraokeSheet: View {
    @EnvironmentObject private var karaoke: KaraokeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Karaoke")
                .font(Velvet.Font.bold(20, relativeTo: .title3))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("karaokeSheet")

            Picker("Mode", selection: $karaoke.mode) {
                ForEach(KaraokeModel.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("karaokeMode")

            if karaoke.mode == .karaoke {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Voice level")
                            .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                        Spacer()
                        Text("\(Int((karaoke.voiceLevel * 100).rounded()))%")
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.muted)
                            .monospacedDigit()
                    }
                    Slider(value: $karaoke.voiceLevel, in: 0...1)
                        .tint(Velvet.Color.primary)
                        .accessibilityLabel("Voice level")
                        .accessibilityValue("\(Int((karaoke.voiceLevel * 100).rounded())) percent")
                        .accessibilityIdentifier("karaokeVoiceLevel")
                }
            }

            // One line: what is happening, or "On". Always there so the sheet does not jump.
            Text(karaoke.status ?? " ")
                .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                .foregroundColor(karaoke.status == "On" ? Velvet.Color.text : Velvet.Color.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("karaokeStatus")

            Spacer(minLength: 0)

            Text("Uses the voice your Gufy server separated. Downloads on Wi-Fi.")
                .font(Velvet.Font.medium(12, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.faint)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .velvetBackground(nil)
        .onAppear { karaoke.sheetOpened() }
    }
}
