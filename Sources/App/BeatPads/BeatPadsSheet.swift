import SwiftUI

// Batch 9e (Beat pads): the sheet from Now Playing > More.
// It owns its BeatPadsModel; closing the sheet stops the loop and puts stems and karaoke back.
struct BeatPadsSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @StateObject private var model = BeatPadsModel()

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Beat pads")
                    .font(Velvet.Font.bold(20, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                    .padding(.top, 20)
                if !model.hasGrid {
                    Text("No beat grid for this song yet")
                        .font(.footnote)
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityIdentifier("beatPadsNoGrid")
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    pad("padLoop", model.looping ? "Looping" : "Loop bar", "repeat", active: model.looping,
                        off: !model.hasGrid) { model.toggleLoop() }
                    pad("padBackBeat", "Back a beat", "backward.frame", off: !model.hasGrid) { model.jump(beats: -1) }
                    pad("padNextBeat", "Next beat", "forward.frame", off: !model.hasGrid) { model.jump(beats: 1) }
                    pad("padBackBar", "Back a bar", "backward.end", off: !model.hasGrid) { model.jump(bars: -1) }
                    pad("padNextBar", "Next bar", "forward.end", off: !model.hasGrid) { model.jump(bars: 1) }
                    pad("padDropVocals", model.vocalsDropped ? "Vocals out" : "Drop vocals", "mic.slash",
                        active: model.vocalsDropped, waiting: model.pending.contains(.dropVocals),
                        off: !model.hasGrid || model.voiceUnavailableReason != nil,
                        reason: model.voiceUnavailableReason) { model.tap(.dropVocals) }
                    stemPad("padDrums", "Drums", "waveform", .drums)
                    stemPad("padBass", "Bass", "speaker.wave.2", .bass)
                    stemPad("padOther", "Other", "guitars", .other)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .background(Velvet.Color.groundTop.ignoresSafeArea())
        .accessibilityIdentifier("beatPadsSheet")
        .onAppear { model.open(player: player, karaoke: karaoke, stemMixer: stemMixer, songInfo: songInfo) }
        .onDisappear { model.close() }
        .onChange(of: player.currentSong?.identity) { _, _ in model.songChanged() }
    }

    private func stemPad(_ id: String, _ title: String, _ icon: String, _ which: BeatPadsModel.Pad) -> some View {
        let muted = model.mutedStems.contains(which)
        return pad(id, muted ? "\(title) out" : title, icon, active: muted, waiting: model.pending.contains(which),
                   off: !model.hasGrid || model.stemsUnavailableReason != nil,
                   reason: model.stemsUnavailableReason) { model.tap(which) }
    }

    // One big pad button. A small dot shows an action waiting for the next beat or bar.
    private func pad(_ id: String, _ title: String, _ icon: String, active: Bool = false, waiting: Bool = false,
                     off: Bool, reason: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 26, weight: .semibold))
                Text(title).font(Velvet.Font.semibold(15, relativeTo: .body))
                if off, let reason = reason {
                    Text(reason).font(.caption2)
                }
            }
            .foregroundColor(active ? Velvet.Color.ink : Velvet.Color.text)
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(RoundedRectangle(cornerRadius: Velvet.Shape.card)
                .fill(active ? Velvet.Color.primary : Velvet.Color.cardRaised))
            .overlay(alignment: .topTrailing) {
                if waiting {
                    Circle().fill(Velvet.Color.primary).frame(width: 10, height: 10).padding(10)
                }
            }
            .opacity(off ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .disabled(off)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
    }
}
