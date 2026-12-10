import SwiftUI

// Batch 9e (Step tempo): the Home card. Shown only when Batch9Keys.stepTempo is on. TODO(B4): stub.
// Its body can be empty: VStack, not Group, so its .task still runs.
struct StepTempoShelf: View {
    @AppStorage(Batch9Keys.stepTempo) private var stepTempo = Batch9Keys.stepTempoDefault

    var body: some View {
        VStack {}
    }
}
