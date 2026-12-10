import SwiftUI

// Batch 9e (Beat pads): the sheet from Now Playing > More. TODO(B1): stub; B1 builds the pads.
// It owns its BeatPadsModel; closing the sheet stops the loop and puts stems and karaoke back.
struct BeatPadsSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var songInfo: SongInfoModel

    var body: some View {
        VStack {
            Text("Beat pads")
        }
        .accessibilityIdentifier("beatPadsSheet")
    }
}
