import Foundation

// Batch 9e (Sing and record): mic recording over the playing song, the takes list, listen back and
// share. TODO(B2): stub.
@MainActor
final class SingRecordModel: ObservableObject {
    @Published var takes = TakeList()
    @Published var isRecording = false
}
