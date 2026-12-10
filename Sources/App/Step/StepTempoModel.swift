import Foundation

// Batch 9e (Step tempo): steps from CMPedometer, songs that fit them. TODO(B4): stub.
@MainActor
final class StepTempoModel: ObservableObject {
    static let shared = StepTempoModel()

    @Published var state: StepState = .off
}
