import SwiftUI
import QuartzCore
import Metal

// Runs the full-screen Milk view: owns the engine and the renderer, asks the display link for frames,
// feeds the engine the music, and moves between presets.
//
// Battery rules: frames are made only while the view is on screen and the app is in front (the display
// link is stopped otherwise), at 30 per second in Low Power Mode or a hot phone. The sound is measured
// only while the view is on screen (MilkAudio). A while after the view is gone the big pictures are given back.

// The display link keeps its target alive, so it gets this small stand-in that only points back weakly.
@MainActor
private final class MilkLinkTarget: NSObject {
    weak var model: MilkModel?
    @objc func tick(_ link: CADisplayLink) { model?.tick(link) }
}

@MainActor
final class MilkModel: ObservableObject {
    // What the screen shows around the picture.
    @Published private(set) var presetName = "Milk"
    @Published private(set) var nameShown = false          // the name fades in for 2 s at every change
    @Published var overlayShown = false                    // tap toggles the buttons
    @Published private(set) var favourites: [String] = [] // starred looks, by name, in the order starred

    let renderer: MilkRenderer?
    private var engine: MilkEngine?
    private weak var layer: CAMetalLayer?
    private weak var player: PlayerModel?
    private weak var equalizer: EqualizerModel?

    private let id = UUID()
    private var link: CADisplayLink?
    private let target = MilkLinkTarget()
    private var observers: [NSObjectProtocol] = []
    private var running = false          // on screen and the app in front
    private var onScreen = false
    private var foreground = true
    private var releaseTask: Task<Void, Never>?
    private var saverToken: UUID?        // the Saver watcher of the current appearance (nil = none)
    private var nameTask: Task<Void, Never>?

    // Settings, read when the view appears.
    private var quality = MilkQuality.medium
    private var fixed: Int?              // a chosen preset, or nil for Shuffle
    private var favouritesOnly = false   // Shuffle favourites
    private var shufflePool: [Int] = []  // the looks Shuffle may pick from
    private var changeOnDrop = true      // "Change look on the drop" (Shuffle and Shuffle favourites only)
    private var changeEvery: Float = Float(MilkShow.defaultChangeEvery)

    // Frame state.
    private var aspect: Float = 9.0 / 16.0
    private var lastStamp: CFTimeInterval = 0
    private var clock: Float = 0
    private var beat = MilkBeat()
    private var shuffle = MilkShuffle(seed: UInt32.random(in: 1...UInt32.max))
    private var colours = [UInt8](repeating: 255, count: MilkPalette.loopSteps * 4)
    private var input = MilkInput()
    private var lastTick: UInt32 = 0
    private var lastTickAt: CFTimeInterval = 0
    private var coverKey: String?
    private var coverReady = false       // the cover picture is in the renderer
    // The song's drops, kept for the song; nothing when there is no map.
    private var dropWatch = MilkDropWatch()

    init() {
        renderer = MilkRenderer()
        target.model = self
    }

    // MARK: the view comes and goes

    func attach(layer: CAMetalLayer) {
        layer.device = renderer?.device
        layer.pixelFormat = MilkRenderer.screenFormat
        layer.framebufferOnly = true
        self.layer = layer
    }

    func appear(player: PlayerModel, equalizer: EqualizerModel) {
        self.player = player
        self.equalizer = equalizer
        onScreen = true
        readSettings()
        MilkAudio.setVisible(id, true)
        equalizer.setMilkWanted(true)
        observers.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyFrameRate(); self?.updateRunning() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyFrameRate() }
        })
        // The Saver look being switched stops or restarts the drawing.
        let token = UUID()
        saverToken = token
        SaverWatch.watch { [weak self] in
            guard let self, self.saverToken == token else { return false }
            self.updateRunning()
            return true
        }
        updateRunning()
    }

    func disappear() {
        onScreen = false
        saverToken = nil
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers = []
        MilkAudio.setVisible(id, false)
        equalizer?.setMilkWanted(false)
        nameTask?.cancel()
        updateRunning()
    }

    func setForeground(_ on: Bool) {
        foreground = on
        updateRunning()
    }

    // The picture's shape follows the view's shape.
    func viewSizeChanged(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        aspect = Float(size.width / size.height)
        let picture = quality.size(aspect: aspect)
        engine?.aspect = aspect
        engine?.setSize(picture)
        if running { renderer?.setPictureSize(picture) }
    }

    private func updateRunning() {
        // Not while still: the Saver look or Low Power Mode (the screen stays black).
        let shouldRun = onScreen && foreground && !SaverWatch.lowPowerOrSaver
        if shouldRun == running { return }
        running = shouldRun
        if shouldRun {
            releaseTask?.cancel()
            makeEngineIfNeeded()
            renderer?.setPictureSize(quality.size(aspect: aspect))
            lastStamp = 0
            startLink()
            if engine != nil && !nameShown { flashName() }
        } else {
            link?.invalidate()
            link = nil
            // Give the pictures back if it stays away.
            releaseTask?.cancel()
            releaseTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(MilkShow.releaseDelay * 1_000_000_000))
                if Task.isCancelled { return }
                self?.renderer?.release()
            }
        }
    }

    private func startLink() {
        link?.invalidate()
        let newLink = CADisplayLink(target: target, selector: #selector(MilkLinkTarget.tick(_:)))
        newLink.add(to: .main, forMode: .common)
        link = newLink
        applyFrameRate()
    }

    private func applyFrameRate() {
        let fps = Float(MilkShow.framesPerSecond(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                                 thermal: ProcessInfo.processInfo.thermalState))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
    }

    // MARK: settings and presets

    private func readSettings() {
        let defaults = UserDefaults.standard
        quality = MilkQuality(rawValue: defaults.string(forKey: MilkShow.qualityKey) ?? "") ?? .medium
        let names = MilkEngine.presets.map(\.name)
        let choice = MilkChoice.from(saved: defaults.string(forKey: MilkShow.presetKey) ?? MilkShow.shuffleValue, names: names)
        fixed = choice.fixedIndex
        favouritesOnly = choice == .shuffleFavourites
        favourites = MilkFavourites.clean(defaults.stringArray(forKey: MilkFavourites.key) ?? [], names: names)
        changeOnDrop = defaults.object(forKey: MilkDrops.settingKey) as? Bool ?? true
        updatePool()
        let saved = defaults.object(forKey: MilkShow.changeEveryKey) as? Int ?? MilkShow.defaultChangeEvery
        changeEvery = Float(MilkShow.cleanChangeEvery(saved))
    }

    private func makeEngineIfNeeded() {
        if engine != nil { return }
        let count = MilkEngine.presets.count
        let start = fixed ?? (count > 0 ? nextLook(except: -1) : 0)
        let made = MilkEngine(selected: start, aspect: aspect, size: quality.size(aspect: aspect))
        made.hasCover = coverReady
        engine = made
        updateName()
    }

    // The looks Shuffle may pick from (all, or the starred ones in Shuffle favourites).
    private func updatePool() {
        shufflePool = MilkFavourites.shufflePool(names: MilkEngine.presets.map(\.name), favourites: favourites,
                                                 favouritesOnly: favouritesOnly)
    }

    // A random look for Shuffle, other than `current`.
    private func nextLook(except current: Int) -> Int {
        if favouritesOnly { return shuffle.pick(from: shufflePool, except: current) }
        return shuffle.pick(count: MilkEngine.presets.count, except: current)
    }

    // MARK: favourites

    var isFavourite: Bool { favourites.contains(presetName) }

    // The star: adds the showing look to the favourites, or takes it out again.
    func toggleFavourite() {
        guard let engine = engine, engine.selected < MilkEngine.presets.count else { return }
        let name = MilkEngine.presets[engine.selected].name
        favourites = MilkFavourites.toggled(favourites, name: name)
        UserDefaults.standard.set(favourites, forKey: MilkFavourites.key)
        updatePool()
    }

    // MARK: change look on the drop

    private var wantsDrops: Bool { changeOnDrop && fixed == nil }

    // The song's map, fetched once for each song (SongInfoModel keeps it) and turned into drop times. No
    // server, no map or the setting off: no drops, and Shuffle goes on with its timer.
    func mapChanged(song: BlendSong?, info: SongInfoModel) async {
        readSettings()
        dropWatch.reset(drops: [])
        guard wantsDrops, let song = song else { return }
        guard let map = await info.quietMap(for: song) else { return }
        if Task.isCancelled { return }
        dropWatch.reset(drops: MilkDrops.times(in: map))
    }

    // A look change on a drop: a quick cut, and the stay starts again.
    private func changeOnDropNow(_ engine: MilkEngine) {
        engine.transitionSeconds = 0.8
        engine.select(nextLook(except: engine.selected))
        shuffle.restart()
        updateName()
        flashName()
    }

    private func updateName() {
        let list = MilkEngine.presets
        if let engine = engine, engine.selected < list.count {
            presetName = list[engine.selected].name
        } else {
            presetName = "Milk"
        }
    }

    // Swipe or button: the previous (-1) or next (+1) preset. Shuffle starts its stay again.
    func step(_ direction: Int) {
        guard let engine = engine else { return }
        let count = MilkEngine.presets.count
        engine.transitionSeconds = 2.5
        engine.select(MilkShow.neighbour(of: engine.selected, step: direction, count: count))
        shuffle.restart()
        updateName()
        flashName()
    }

    // The name shows for 2 seconds.
    private func flashName() {
        nameTask?.cancel()
        nameShown = true
        nameTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            self?.nameShown = false
        }
    }

    // MARK: the cover's colours

    // Worked out once for each cover: a 48 x 48 copy of the picture, its main colours, then the loop.
    func coverChanged(track: Track?, app: AppModel) async {
        readSettings()
        let key = track?.key
        if key == coverKey { return }
        coverKey = key
        var found: [SIMD3<UInt8>] = []
        if let track = track, !app.isFake, let thumb = track.thumb, let server = app.server,
           let image = await CoverStore.shared.image(thumb: thumb, side: 150, server: server) {
            found = MilkPalette.mainColours(Self.pixels(of: image))
        }
        if found.isEmpty, let track = track,
           let tint = await CoverTint.tint(thumb: track.thumb, title: track.title, model: app) {
            found = Self.shades(of: tint)       // no picture to read (the demo library): its single colour, in three shades
        }
        colours = MilkPalette.loop(found)
        renderer?.setPalette(colours)
        await makeCoverTexture(track: track, app: app)
    }

    // The cover picture for the two cover looks: made once per song at the quality size, off the main
    // thread, then handed to the renderer in one upload. No cover (or the demo): the looks use the colour loop.
    private func makeCoverTexture(track: Track?, app: AppModel) async {
        let side = quality.longSide
        var bytes: [UInt8]?
        if let track = track, !app.isFake, let thumb = track.thumb, let server = app.server,
           let image = await CoverStore.shared.image(thumb: thumb, side: side, server: server) {
            bytes = await Task.detached(priority: .utility) { MilkCoverPixels.squareBytes(of: image, side: side) }.value
        }
        if Task.isCancelled { return }
        renderer?.setCover(bytes, side: side)
        coverReady = bytes != nil
        engine?.hasCover = coverReady
    }

    // A tiny copy of the cover as RGB pixels.
    private static func pixels(of image: UIImage, side: Int = 48) -> [SIMD3<UInt8>] {
        guard let cg = image.cgImage else { return [] }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        var out: [SIMD3<UInt8>] = []
        out.reserveCapacity(side * side)
        for i in 0..<(side * side) {
            out.append(SIMD3<UInt8>(bytes[i * 4], bytes[i * 4 + 1], bytes[i * 4 + 2]))
        }
        return out
    }

    // The demo library has one colour per cover: a darker, the plain and a lighter shade of it.
    private static func shades(of tint: RGBColor) -> [SIMD3<UInt8>] {
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        func mixed(_ toward: Double, _ amount: Double) -> SIMD3<UInt8> {
            SIMD3<UInt8>(byte(tint.r + (toward - tint.r) * amount),
                         byte(tint.g + (toward - tint.g) * amount),
                         byte(tint.b + (toward - tint.b) * amount))
        }
        return [mixed(0, 0.45), mixed(0, 0), mixed(1, 0.35)]
    }

    // MARK: one frame

    fileprivate func tick(_ link: CADisplayLink) {
        guard running, let engine = engine, let renderer = renderer, let layer = layer else { return }
        let now = link.timestamp
        let dt = lastStamp == 0 ? Float(1.0 / 60.0) : Float(min(max(now - lastStamp, 0), 0.1))
        lastStamp = now
        clock += dt

        // Real sound while it arrives, else the pretend music.
        let playing = player?.isPlaying ?? false
        var real = false
        if playing {
            let latest = MilkAudio.latest()
            if latest.tick != lastTick {
                lastTick = latest.tick
                lastTickAt = now
            }
            real = now - lastTickAt <= MilkShow.staleAfter && lastTickAt > 0
            if real {
                input.energies = latest.energies
                let bands = EdgeAudio.latest().levels
                if bands.count == 8 { input.bands = bands }
                MilkAudio.readWave(into: &input)
            }
        }
        if !real { input = MilkShow.pretend(clock: clock) }

        // Shuffle moves on at a beat once the stay is over.
        let onBeat = beat.hear(low: input.energies.x, dt: dt)
        if fixed == nil,
           let picked = shuffle.advance(dt: dt, hold: changeEvery, beat: onBeat, count: MilkEngine.presets.count,
                                        current: engine.selected) {
            // Shuffle favourites chooses from the starred looks instead.
            let next = favouritesOnly ? shuffle.pick(from: shufflePool, except: engine.selected) : picked
            engine.transitionSeconds = 2.5
            engine.select(next)
            updateName()
            flashName()
        }

        // A drop in the song (from its map): change look now. Uses the time the player shows; no extra timer.
        if playing, wantsDrops, !dropWatch.drops.isEmpty, let player = player,
           dropWatch.update(time: player.elapsed()) {
            changeOnDropNow(engine)
        }

        engine.step(dt: dt, input: input, colours: colours, feel: MilkFeel())
        renderer.render(uniforms: engine.uniforms, draw: engine.draw, to: layer)
    }
}

// The cover as RGBA bytes, a square of `side` pixels (the middle of the picture, if it is not square).
// Plain drawing with no main-thread state, so it can run on a background thread.
enum MilkCoverPixels {
    static func squareBytes(of image: UIImage, side: Int) -> [UInt8]? {
        guard side > 0, let cg = image.cgImage else { return nil }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            // Scale so the short side fills the square; the long side is cut off evenly at both ends.
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            let scale = CGFloat(side) / min(w, h)
            let rect = CGRect(x: (CGFloat(side) - w * scale) / 2, y: (CGFloat(side) - h * scale) / 2,
                              width: w * scale, height: h * scale)
            context.draw(cg, in: rect)
            return true
        }
        return drawn ? bytes : nil
    }
}
