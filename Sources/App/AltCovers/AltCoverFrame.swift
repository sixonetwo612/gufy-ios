import SwiftUI
import UIKit

// Batch 9a (B5): wraps an album cover. When the album has alternate pictures (AltCoverStore) and
// Batch9Keys.altCoverSeconds is not 0, it shows the cover and the pictures in turn (AltCoverMath), else just `content`.
// A picture is drawn over `content` at content's size, clipped to `corner`, so the layout never moves.
// Stops while the app is in the background or in Low Power Mode.
struct AltCoverFrame<Content: View>: View {
    let albumKey: String
    let corner: CGFloat
    let content: Content

    @ObservedObject private var store = AltCoverStore.shared

    init(albumKey: String, corner: CGFloat = Velvet.Shape.cover, @ViewBuilder content: () -> Content) {
        self.albumKey = albumKey
        self.corner = corner
        self.content = content()
    }

    var body: some View {
        // With no alternates there is nothing extra at all: just the cover.
        let names = store.names(for: albumKey)
        content.overlay {
            if !names.isEmpty {
                AltCoverSlides(names: names, corner: corner, store: store)
            }
        }
    }
}

// The slides drawn over the cover. Slide 0 is the album's own cover (nothing drawn), slide n is names[n - 1].
private struct AltCoverSlides: View {
    let names: [String]
    let corner: CGFloat
    let store: AltCoverStore

    @AppStorage(Batch9Keys.altCoverSeconds) private var seconds = Batch9Keys.altCoverSecondsDefault
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var scale
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var slide = 0           // the slide showing now
    @State private var before = 0          // the slide that was showing, kept under the new one while it dissolves in
    @State private var pictures: [String: UIImage] = [:]   // only the current and the next one
    @State private var pixels = 600

    // The loop restarts when any of these change.
    private struct LoopKey: Hashable {
        let names: [String]
        let seconds: Int
        let running: Bool
    }

    private var running: Bool { scenePhase == .active && !lowPower }

    var body: some View {
        ZStack {
            ForEach(Array(names.enumerated()), id: \.element) { place, name in
                if let picture = pictures[name] {
                    let here = place + 1 == slide
                    let leaving = place + 1 == before && slide != 0
                    GeometryReader { box in
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFill()
                            .frame(width: box.size.width, height: box.size.height)
                            .clipped()
                    }
                    .opacity(here || leaving ? 1 : 0)
                    .zIndex(here ? 1 : 0)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .allowsHitTesting(false)
        // One element for tests (and VoiceOver): the number of the slide showing.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Alternate covers")
        .accessibilityIdentifier("altCoverFrame")
        .accessibilityValue("\(min(slide, names.count))")
        .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { side in
            pixels = Int(max(200, side * scale))
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        // The slideshow: a sleeping loop that ends by itself when the view leaves the screen.
        .task(id: LoopKey(names: names, seconds: seconds, running: running)) {
            if slide > names.count { slide = 0; before = 0 }
            guard running, names.count > 0, let interval = AltCoverMath.interval(seconds: seconds) else {
                pictures = [:]
                return
            }
            let total = names.count + 1
            while !Task.isCancelled {
                let next = AltCoverMath.nextIndex(after: slide, count: total)
                await keepOnly([slide, next])
                try? await Task.sleep(for: .seconds(interval))
                if Task.isCancelled { return }
                before = slide
                withAnimation(.easeInOut(duration: 0.8)) { slide = next }
            }
        }
    }

    // Loads the pictures for these slides (off the main thread) and lets go of all others.
    private func keepOnly(_ wanted: [Int]) async {
        let wantedNames = Set(wanted.filter { $0 > 0 && $0 <= names.count }.map { names[$0 - 1] })
        // Keep the one that is dissolving out until the next round.
        pictures = pictures.filter { wantedNames.contains($0.key) }
        for name in wantedNames where pictures[name] == nil {
            let url = store.url(for: name)
            let side = pixels
            let loaded = await Task.detached(priority: .utility) { AltCoverStore.loadImage(at: url, maxPixel: side) }.value
            if Task.isCancelled { return }
            if let loaded = loaded { pictures[name] = loaded }
        }
    }
}
