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
    private var nameTask: Task<Void, Never>?

    // Settings, read when the view appears.
    private var quality = MilkQuality.medium
    private var fixed: Int?              // a chosen preset, or nil for Shuffle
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
            MainActor.assumeIsolated { self?.applyFrameRate() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyFrameRate() }
        })
        updateRunning()
    }

    func disappear() {
        onScreen = false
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
        let shouldRun = onScreen && foreground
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
        fixed = MilkShow.fixedPreset(saved: defaults.string(forKey: MilkShow.presetKey) ?? MilkShow.shuffleValue, names: names)
        let saved = defaults.object(forKey: MilkShow.changeEveryKey) as? Int ?? MilkShow.defaultChangeEvery
        changeEvery = Float(MilkShow.cleanChangeEvery(saved))
    }

    private func makeEngineIfNeeded() {
        if engine != nil { return }
        let count = MilkEngine.presets.count
        let start = fixed ?? (count > 0 ? shuffle.pick(count: count, except: -1) : 0)
        let made = MilkEngine(selected: start, aspect: aspect, size: quality.size(aspect: aspect))
        engine = made
        updateName()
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
           let next = shuffle.advance(dt: dt, hold: changeEvery, beat: onBeat, count: MilkEngine.presets.count,
                                      current: engine.selected) {
            engine.select(next)
            updateName()
            flashName()
        }

        engine.step(dt: dt, input: input, colours: colours, feel: MilkFeel())
        renderer.render(uniforms: engine.uniforms, draw: engine.draw, to: layer)
    }
}
