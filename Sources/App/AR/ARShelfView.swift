import ARKit
import AVFoundation
import RealityKit
import SwiftUI

// Full-screen AR album shelf (PLAN-ar-shelf.md). Real AR when the phone supports it and the
// camera is allowed; otherwise (Simulator, demo mode, no camera) the same shelf on a dark
// backdrop that you turn by dragging.
struct ARShelfView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var tracking = false

    private var albums: [Album] { ShelfLayout.albums(model.index.albums) }

    // AR only when supported, not in a demo (-FakePlex) and the camera is not refused.
    private var useAR: Bool {
        guard !model.isFake, ARWorldTrackingConfiguration.isSupported else { return false }
        let camera = AVCaptureDevice.authorizationStatus(for: .video)
        return camera != .denied && camera != .restricted
    }

    private var status: String {
        let n = albums.count
        if n == 0 { return "No albums yet" }
        if useAR && !tracking { return "Move your phone to find the room" }
        return n == 1 ? "1 album" : "\(n) albums"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ShelfRepresentable(useAR: useAR, albums: albums, server: model.server, loadCovers: !model.isFake,
                               onTracking: { tracking = $0 }, onPick: pick)
                .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.leading, 16)
            .padding(.top, 8)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("arShelfClose")
        }
        .overlay(alignment: .bottom) {
            Text(status)
                .font(.caption)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .accessibilityIdentifier("arShelfStatus")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("arShelfView")
    }

    // A tapped album: light tap feel, then play it from the first song.
    private func pick(_ album: Album) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        player.play(tracks: album.tracks, from: 0, shuffle: false)
    }
}

// Hands the RealityKit view to SwiftUI. The coordinator (ShelfScene) owns the scene.
private struct ShelfRepresentable: UIViewRepresentable {
    let useAR: Bool
    let albums: [Album]
    let server: PlexServer?
    let loadCovers: Bool
    let onTracking: (Bool) -> Void
    let onPick: (Album) -> Void

    func makeCoordinator() -> ShelfScene {
        ShelfScene(useAR: useAR, albums: albums, server: server, loadCovers: loadCovers,
                   onTracking: onTracking, onPick: onPick)
    }

    func makeUIView(context: Context) -> ARView { context.coordinator.arView }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.update(albums: albums, server: server)
    }

    // Closing the shelf stops the camera and any picture loading.
    static func dismantleUIView(_ uiView: ARView, coordinator: ShelfScene) {
        coordinator.stop()
    }
}
