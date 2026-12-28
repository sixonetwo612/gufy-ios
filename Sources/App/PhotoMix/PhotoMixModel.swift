import UIKit

// The page's state: the photo read, the touched spot and the songs picked for it. Gone when the page closes.
@MainActor
final class PhotoMixModel: ObservableObject {
    struct Result {
        let tracks: [Track]
        let line: String
    }

    @Published private(set) var read: PhotoRead?
    @Published private(set) var spot: CGPoint?       // 0...1 of the whole photo; nil = all of it
    @Published private(set) var result: Result?
    @Published private(set) var reading = false
    @Published private(set) var failed = false

    private var readTask: Task<Void, Never>?
    private var pickTask: Task<Void, Never>?

    // A new photo. `load` gives the picture (nil when it can not be opened).
    func open(_ load: @escaping () async -> UIImage?) {
        clear()
        reading = true
        readTask = Task { [weak self] in
            var fresh: PhotoRead?
            if let image = await load() { fresh = await PhotoSound.read(image) }
            guard let self, !Task.isCancelled else { return }
            self.reading = false
            self.read = fresh
            self.failed = fresh == nil
        }
    }

    // Back to the start: the photo and everything worked out from it is dropped.
    func clear() {
        readTask?.cancel()
        pickTask?.cancel()
        read = nil
        spot = nil
        result = nil
        reading = false
        failed = false
    }

    func touch(_ unit: CGPoint?) {
        spot = unit
    }

    // Picks the songs for the photo and spot, without the ones `held` keeps back today.
    func pick(tracks: [Track], held: SuggestLess, traits: TraitsSnapshot) {
        pickTask?.cancel()
        guard let read else { return }
        let spot = spot.map { (x: Double($0.x), y: Double($0.y)) }
        // The scene is about the whole photo: a touched spot goes by its own light and colour alone.
        let labels = spot == nil ? read.labels : []
        let day = SuggestLess.day()
        pickTask = Task { [weak self] in
            let fresh = await Task.detached(priority: .userInitiated) { () -> Result in
                let look = PhotoMix.look(rgba: read.rgba, width: read.width, height: read.height, spot: spot)
                let target = PhotoMix.target(look: look, labels: labels)
                let songs = PhotoMix.pick(tracks: held.allowed(tracks, day: day), target: target, traits: { traits.traits(for: $0) })
                return Result(tracks: songs, line: PhotoMix.line(look: look, target: target))
            }.value
            // A newer pick (or another photo) wins.
            guard let self, !Task.isCancelled else { return }
            self.result = fresh
        }
    }
}
