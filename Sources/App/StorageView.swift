import SwiftUI

// Settings > Downloads > Storage (phase 12 batch 7). Rules: Core/StorageReport.swift.
struct StorageView: View {
    var body: some View {
        List {
            Text("Storage")   // TODO(builder C): sizes per StorageKind, free space, Clear per cache
        }
        .navigationTitle("Storage")
    }
}
