import Foundation

// Batch 9e (Beat pads): what the pads do to the playing song. TODO(B1): stub.
@MainActor
final class BeatPadsModel: ObservableObject {
    @Published var grid: BeatGrid?
    @Published var looping = false
}
