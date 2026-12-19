import SwiftUI

// The stem mixer: four sliders (Voice, Drums, Bass, Other) that turn those parts of the playing song up
// or down, three quick presets, Reset, one status line and the "Use on mobile data" switch.
// Opened from Now Playing ("slider.vertical.3").
struct StemMixerSheet: View {
    @EnvironmentObject private var stem: StemMixerModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Mixer")
                    .font(Velvet.Font.bold(20, relativeTo: .title3))
                    .foregroundColor(Velvet.Color.text)
                    .accessibilityIdentifier("stemMixerSheet")

                presets

                slider("Voice", value: $stem.levels.voice, id: "stemVoice")
                slider("Drums", value: $stem.levels.drums, id: "stemDrums")
                slider("Bass", value: $stem.levels.bass, id: "stemBass")
                slider("Other", value: $stem.levels.other, id: "stemOther")

                HStack {
                    // One line: what is happening. Always there so the sheet does not jump.
                    Text(stem.status)
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(stem.status == "Ready" ? Velvet.Color.text : Velvet.Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("stemStatus")
                    Spacer()
                    Button("Reset") { stem.reset() }
                        .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                        .foregroundColor(stem.levels.isFlat ? Velvet.Color.faint : Velvet.Color.text)
                        .disabled(stem.levels.isFlat)
                        .accessibilityIdentifier("stemReset")
                }

                stageSection

                Toggle("Use on mobile data", isOn: $stem.mobileData)
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                    .tint(Velvet.Color.primary)
                    .accessibilityIdentifier("stemMobileData")

                Text("Turns the parts of the song up or down. Your Gufy server prepares the parts ahead of time; they download on Wi-Fi unless you allow mobile data, and only while a slider is moved. Sound is about 46 ms late while the mixer is on.")
                    .font(Velvet.Font.medium(12, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .velvetBackground(nil)
        .onAppear { stem.sheetOpened() }
    }

    // Stage: put the parts around you. Plain controls only: no moving head picture, so Saver needs no special case.
    private var stageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Stage", isOn: $stem.stageOn)
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .tint(Velvet.Color.primary)
                .accessibilityIdentifier("stemStage")
            if stem.stageOn {
                HStack(spacing: 8) {
                    ForEach(StagePreset.allCases, id: \.self) { preset in
                        stageChip(preset)
                    }
                    Spacer()
                    Button("Recenter") { stem.recenter() }
                        .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                        .frame(minHeight: 40)
                        .accessibilityIdentifier("stemRecenter")
                }
                Toggle("Lean in to solo", isOn: $stem.leanOn)
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                    .tint(Velvet.Color.primary)
                    .accessibilityIdentifier("stemLean")
                Text("With AirPods, turn toward a part and it gets louder while the rest steps back. Facing forward plays the whole band. Wide needs the smallest turn.")
                    .font(Velvet.Font.medium(12, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.faint)
            }
            Text("Places voice in front, drums behind, bass and other around you. With AirPods the band stays in place when you turn your head; Recenter sets where front is.")
                .font(Velvet.Font.medium(12, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.faint)
        }
    }

    private func stageChip(_ preset: StagePreset) -> some View {
        let chosen = stem.stagePreset == preset
        return Button(action: { stem.stagePreset = preset }) {
            Text(preset.rawValue)
                .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                .foregroundColor(chosen ? Velvet.Color.ink : Velvet.Color.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Capsule().fill(chosen ? Velvet.Color.text : Velvet.Color.cardRaised))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("stemStage\(preset.rawValue)")
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("No voice", levels: .noVoice, id: "stemPresetNoVoice")
                chip("Only voice", levels: .onlyVoice, id: "stemPresetOnlyVoice")
                chip("No drums", levels: .noDrums, id: "stemPresetNoDrums")
            }
            .padding(.horizontal, 2)
        }
    }

    private func chip(_ title: String, levels: StemLevels, id: String) -> some View {
        let chosen = stem.levels == levels
        return Button(action: { stem.setPreset(levels) }) {
            Text(title)
                .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                .foregroundColor(chosen ? Velvet.Color.ink : Velvet.Color.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Capsule().fill(chosen ? Velvet.Color.text : Velvet.Color.cardRaised))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func slider(_ title: String, value: Binding<Float>, id: String) -> some View {
        let percent = Int((value.wrappedValue * 100).rounded())
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Text("\(percent)%")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .monospacedDigit()
            }
            Slider(value: value, in: 0...1)
                .tint(Velvet.Color.primary)
                .accessibilityLabel(title)
                .accessibilityValue("\(percent)%")
                .accessibilityIdentifier(id)
        }
    }
}
