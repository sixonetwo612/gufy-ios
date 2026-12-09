import SwiftUI

// Batch 9a (B5): a tracker's tile: the sheet's looping glow GIF with the artist's name (made once per sheet and
// cached), or a still tile when Batch9Keys.sheetGifs is off, in Low Power Mode or in the background.
// B3 places it in the tracker list.
struct SheetGlowTile: View {
    let sheetID: String
    let artist: String

    @AppStorage(Batch9Keys.sheetGifs) private var gifsOn = Batch9Keys.sheetGifsDefault
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var scale
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var frames: [UIImage] = []
    @State private var shown = 0

    // The tile is about 160 pt; the frames are made at that size times the screen scale (kept small).
    private var pixels: Int { min(Int(160 * scale), 360) }
    private var moving: Bool { gifsOn && !lowPower && scenePhase == .active && frames.count > 1 }

    // Re-make or re-read the frames when any of these change.
    private struct LoadKey: Hashable {
        let sheetID: String
        let artist: String
        let full: Bool
    }

    var body: some View {
        ZStack {
            if frames.indices.contains(shown) {
                Image(uiImage: frames[shown]).resizable().scaledToFill()
            } else {
                Color.black.opacity(0.3)   // while the frames are being made
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(artist)
        .accessibilityIdentifier("sheetGlowTile")
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        // Make or read the frames off the main thread. With the setting off only the first frame is needed.
        .task(id: LoadKey(sheetID: sheetID, artist: artist, full: gifsOn)) {
            let (id, name, px, full) = (sheetID, artist, pixels, gifsOn)
            let made = await Task.detached(priority: .utility) {
                SheetGlowMaker.frames(sheetID: id, artist: name, pixels: px, full: full)
            }.value
            frames = made
            shown = 0
        }
        // The loop runs only while the tile is on screen and allowed to move; it ends when the view goes away.
        .task(id: moving) {
            guard moving else {
                shown = 0   // still: the first frame
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(SheetGlowMath.frameDelay))
                if Task.isCancelled { return }
                shown = SheetGlowMath.nextFrame(after: shown, count: frames.count)
            }
        }
    }
}
