import SwiftUI

// The mini player edge visualizer, "Liquid bar": the top edge of the mini player bends up with the
// music, with a thin glowing rim, up to 24, 36 or 52 points above the bar (Settings > Height). Looks and maths: Sources/Core/EdgeViz.swift.
// The pixels come from the colour effect in EdgeViz.metal.
//
// Where it sits: it is its OWN layer, not part of the mini player. The mini player reports where it is
// on screen (EdgeBarFrame, from MiniPlayerView) and this layer is laid over the whole tab view at that
// spot, so the system's glass bar on iOS 26 can never clip it. It takes no layout space, lists scroll
// under it, and it never catches a touch.
//
// Battery rules: it draws only while the app is in front, the mini player is on screen and Now Playing is
// closed. When music stops and the edge has settled flat, the timeline pauses, so nothing runs while
// idle. In Low Power Mode it drops to 30 frames a second without the soft shadow. No timers, no polling.

// Where the mini player is on screen right now (in window coordinates). Shared, because the mini
// player and the layer are far apart in the view tree.
@MainActor
final class EdgeBarFrame: ObservableObject {
    static let shared = EdgeBarFrame()
    @Published private(set) var rect: CGRect?

    func report(_ new: CGRect) {
        guard new.width > 20, new.height > 10 else { return }
        // Ignore changes smaller than half a point so a settling animation does not redraw for nothing.
        if let old = rect, abs(old.minX - new.minX) < 0.5, abs(old.minY - new.minY) < 0.5,
           abs(old.width - new.width) < 0.5, abs(old.height - new.height) < 0.5 { return }
        rect = new
    }

    func clear() { if rect != nil { rect = nil } }
}

extension View {
    // Put on the mini player: tells the edge layer where the bar is.
    func reportsEdgeBarFrame() -> some View {
        self
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { EdgeBarFrame.shared.report($0) }
            .onDisappear { EdgeBarFrame.shared.clear() }
    }
}

// What one frame draws.
struct EdgeVizFrame {
    var styleA: Float = 0
    var styleB: Float = 0
    var mix: Float = 1
    var columns = [Float](repeating: 0, count: EdgeMath.columns)
    var breath: Float = 0
    var phase: Float = 0
    var palette = EdgePalette.milk          // the colour showing (the new colour while a wipe runs)
    var oldPalette = EdgePalette.milk       // the colour being wiped away (only while a wipe runs)
    var wipeDirection: Float = 0            // 0 none, 1 new song wipe, -1 AutoMix sweep
    var wipeFront: Float = 0
    var extras = [Float](repeating: 0, count: EdgeVizFrame.extrasCount)
    var resting = true      // paused music and everything settled: the timeline may stop

    // The extras list the shader reads: [0] kick glow, [1] voice line strength, [4...27] the voice line's
    // 24 columns, [28...57] the ten sparks (across, height, brightness).
    static let voiceStart = 4
    static let sparkStart = 28
    static let extrasCount = 58
}

// What the view tells the engine each frame.
struct EdgeVizInput {
    var playing: Bool
    var intensity: Float
    var motion: EdgeVizMotion
    var palette: EdgePalette
    var reduceMotion: Bool
    var options: EdgeExtrasOptions
    var cue: EdgeVoiceCue
    var headroom: Float
}

// Keeps the smoothed state between frames. A plain class (not observed): the timeline asks it for a
// frame each tick, and nothing else reads it.
@MainActor
final class EdgeVizEngine {
    private var state = EdgeState()
    private var extras = EdgeExtras()
    private var director = EdgeVizDirector()
    private var fade = EdgeColourFade()
    private var wipe = EdgeColourWipe()
    // A song change that the next frame turns into a wipe or sweep (it needs the colours as they were).
    private var pendingChange: (usesCover: Bool, window: EdgeBlendWindow?)?
    private var last: Date?
    private var lastTick: UInt32 = 0
    private var lastTickAt = Date()
    // No new levels for this long (AirPlay, a tap that is not running) and the edge rests flat.
    private let staleAfter: TimeInterval = 0.4
    // The demo (-FakePlex) has no real sound to measure, so it makes up levels.
    private let demo = ProcessInfo.processInfo.arguments.contains("-FakePlex")

    func setStyle(_ style: EdgeVizStyle) { director.setStyle(style) }

    // A new song started. `window` is the AutoMix blend that brought it in (nil for a normal change).
    func songChanged(usesCover: Bool, window: EdgeBlendWindow?) {
        director.songChanged()
        extras.clock.setTempo(bpm: nil, steady: nil)
        extras.clock.reset()
        pendingChange = (usesCover, window)
    }

    // The song's map arrived (or there is none): its tempo lets the beat bounce land on the beat.
    func setSongMap(_ map: SongMap?) {
        extras.clock.setTempo(bpm: map?.tempo?.bpm, steady: map?.tempo?.steady)
    }

    // The clock starts again after a pause in drawing, so time away never counts.
    func resetClock() { last = nil }

    func frame(at date: Date, _ input: EdgeVizInput) -> EdgeVizFrame {
        let now = date.timeIntervalSinceReferenceDate
        // A song change turns into a wipe (or an AutoMix sweep), starting from the colour on show.
        if let change = pendingChange {
            pendingChange = nil
            if input.reduceMotion || !change.usesCover {
                wipe.stop()
            } else if let window = change.window {
                wipe.startSweep(from: fade.current, to: input.palette,
                                begin: window.start.timeIntervalSinceReferenceDate, duration: window.duration)
            } else {
                wipe.startWipe(from: fade.current, to: input.palette, now: now)
            }
        }
        if !wipe.isActive(now: now) { wipe.stop() }
        fade.setTarget(input.palette)
        if wipe.isActive(now: now) {
            // The wipe replaces the fade: the new colour is simply there, and the wipe uncovers it.
            wipe.retarget(input.palette)
            fade.finish()
        }
        if input.reduceMotion {
            // One calm still picture; the look and colour change at once.
            director.finishBlend()
            fade.finish()
            wipe.stop()
            state = .still
            extras.calm()
        } else if date != last {
            let dt = Float(min(max(last.map { date.timeIntervalSince($0) } ?? 1.0 / 60.0, 0), 0.1))
            last = date
            var bands = [Float](repeating: 0, count: EdgeMath.bands)
            if input.playing {
                if demo {
                    bands = EdgeDemoLevels.bands(at: now)
                } else {
                    let latest = EdgeAudio.latest()
                    if latest.tick != lastTick {
                        lastTick = latest.tick
                        lastTickAt = date
                    }
                    if date.timeIntervalSince(lastTickAt) <= staleAfter { bands = latest.levels }
                }
            }
            let reach = input.headroom * 0.9
            extras.step(bands: bands, playing: input.playing, dt: dt, now: now, phase: state.phase,
                        intensity: input.intensity, options: input.options, cue: input.cue,
                        columns: state.columns, reach: reach)
            state.step(bands: bands, playing: input.playing, dt: dt, intensity: input.intensity,
                       motion: input.motion, pulse: extras.pulse)
            director.advance(by: dt)
            fade.advance(by: dt)
        }
        var out = EdgeVizFrame()
        out.styleA = director.blend.from.shaderIndex
        out.styleB = director.blend.to.shaderIndex
        out.mix = director.blend.weight
        out.columns = state.columns
        out.breath = state.breath
        out.phase = state.phase
        out.palette = fade.current
        if wipe.isActive(now: now) {
            out.oldPalette = wipe.from
            out.wipeDirection = wipe.direction.rawValue
            out.wipeFront = wipe.front(now: now)
        }
        out.extras[0] = extras.glow
        out.extras[1] = extras.voiceGate
        for i in 0..<EdgeExtras.voiceColumns { out.extras[EdgeVizFrame.voiceStart + i] = extras.voice[i] }
        let packed = extras.sparks.packed(limit: input.headroom + EdgeLiquid.glowMargin - 2)
        for i in 0..<packed.count { out.extras[EdgeVizFrame.sparkStart + i] = packed[i] }
        out.resting = !input.playing && state.atRest && extras.atRest && fade.isDone && !wipe.isActive(now: now)
        return out
    }
}

// The layer's measurements, worked out once from the bar's frame.
private struct EdgeLayerSize {
    let bar: CGRect
    let headroom: Float
    var top: CGFloat { CGFloat(headroom + EdgeLiquid.glowMargin) }   // layer top to bar top
    var height: CGFloat { top + CGFloat(EdgeLiquid.cornerDepth) }
    // The bar is a capsule: its corners are half its height.
    var radius: CGFloat { min(bar.height / 2, bar.width / 2) }
}

// The edge itself, for one frame.
private struct EdgeVizShaderView: View {
    let frame: EdgeVizFrame
    let intensity: Float
    let size: EdgeLayerSize
    let lite: Bool

    var body: some View {
        let p = frame.palette
        let o = frame.oldPalette
        let reach = size.headroom * 0.9
        let colMax = frame.columns.max() ?? 0
        // Room for the kick glow and the sparks above the highest column.
        let sparkTop = (0..<EdgeSparks.slots).map { i in
            frame.extras[EdgeVizFrame.sparkStart + i * 3 + 2] > 0.01 ? frame.extras[EdgeVizFrame.sparkStart + i * 3 + 1] : 0
        }.max() ?? 0
        let maxLift = max(colMax * reach, 3 + frame.breath * reach * 0.7, 6, sparkTop + 4)
        Rectangle()
            .fill(Color.white)
            .visualEffect { content, proxy in
                content.colorEffect(ShaderLibrary.edgeViz(
                    .float2(proxy.size),
                    .float(frame.styleA), .float(frame.styleB), .float(frame.mix),
                    .float(intensity), .float(frame.phase), .float(frame.breath),
                    .float(Float(size.top)), .float(Float(size.radius)), .float(reach), .float(maxLift),
                    .float(lite ? 1 : 0),
                    .float4(Float(p.left.r), Float(p.left.g), Float(p.left.b), Float(p.strength)),
                    .float4(Float(p.right.r), Float(p.right.g), Float(p.right.b), p.mode),
                    .float4(Float(o.left.r), Float(o.left.g), Float(o.left.b), Float(o.strength)),
                    .float4(Float(o.right.r), Float(o.right.g), Float(o.right.b), o.mode),
                    .float2(frame.wipeDirection, frame.wipeFront),
                    .floatArray(frame.columns),
                    .floatArray(frame.extras)))
            }
    }
}

// The layer. Put it as an overlay over the whole tab view; it does nothing (and works out nothing)
// while the setting is Off, nothing is playing on screen or Now Playing is open.
struct EdgeLiquidLayer: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var barFrame = EdgeBarFrame.shared
    // Low Power Mode: the line is not drawn at all (and its meter stops). It comes back when the mode ends.
    @ObservedObject private var lowPower = LowPowerWatcher.shared
    let hidden: Bool

    var body: some View {
        // Not drawn in Low Power Mode or with the Saver look (the meter stops too).
        if edgeViz.settings.style != .off, !hidden, !lowPower.isOn, !LookStore.shared.saver, let track = player.currentTrack, let bar = barFrame.rect {
            if !edgeViz.settings.colour.usesCover {
                EdgeLiquidPlacer(bar: bar, songKey: track.key, cover: nil)
            } else {
                CoverTintReader(thumb: track.thumb, title: track.album) { cover in
                    EdgeLiquidPlacer(bar: bar, songKey: track.key, cover: cover)
                }
            }
        }
    }
}

// Puts the drawing exactly over the bar's top edge, however the screen is laid out.
private struct EdgeLiquidPlacer: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    let bar: CGRect
    let songKey: String
    let cover: RGBColor?

    var body: some View {
        let size = EdgeLayerSize(bar: bar, headroom: edgeViz.settings.height.headroom)
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            EdgeLiquidView(songKey: songKey, cover: cover, size: size)
                .frame(width: bar.width, height: size.height)
                .position(x: bar.midX - origin.x, y: bar.minY - origin.y - size.top + size.height / 2)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct EdgeLiquidView: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var lowPower = LowPowerWatcher.shared

    let songKey: String
    let cover: RGBColor?
    let size: EdgeLayerSize

    @State private var engine = EdgeVizEngine()
    @State private var viewerID = UUID()
    @State private var settled = false      // music is off and the edge has gone flat
    @State private var songMap: SongMap?    // the song's map, for the singing line and the beat (nil = none)

    // Drawing at all: the app is in front.
    private var drawing: Bool { scenePhase == .active }
    // Measuring the sound: also only while music plays.
    private var measuring: Bool { drawing && player.isPlaying }
    private var timelinePaused: Bool { reduceMotion || (settled && !player.isPlaying) }
    // The line is running a timeline right now (for the -FxProbe test).
    private var running: Bool { drawing && !timelinePaused }

    private var options: EdgeExtrasOptions {
        let s = edgeViz.settings
        return EdgeExtrasOptions(beatSync: s.beatSync, kickGlow: s.kickGlow, sparks: s.sparks, voiceLine: s.voiceLine)
    }

    // Does this song need its map: only for the singing line and the beat sync.
    private var wantsMap: Bool { edgeViz.settings.voiceLine || edgeViz.settings.beatSync }

    var body: some View {
        let settings = edgeViz.settings
        let neon = EdgeHex.parse(settings.neonHex)
        let palette = EdgePalette.make(settings.colour, cover: cover, neon: neon)
        Group {
            if drawing {
                TimelineView(.animation(minimumInterval: lowPower.isOn ? 1.0 / 30.0 : 1.0 / 60.0, paused: timelinePaused)) { context in
                    let cue: EdgeVoiceCue = (settings.voiceLine && player.isPlaying)
                        ? EdgeVoiceCue.cue(map: songMap, seconds: player.elapsed()) : .unknown
                    let frame = engine.frame(at: context.date, EdgeVizInput(
                        playing: player.isPlaying, intensity: Float(settings.intensity), motion: settings.motion,
                        palette: palette, reduceMotion: reduceMotion, options: options, cue: cue,
                        headroom: size.headroom))
                    EdgeVizShaderView(frame: frame, intensity: Float(settings.intensity),
                                      size: size, lite: lowPower.isOn)
                        .onChange(of: frame.resting) { _, rest in settled = rest }
                }
            }
        }
        .fxMarker(.motion, active: running)
        .onAppear { engine.setStyle(settings.style) }
        .onChange(of: settings.style) { _, style in engine.setStyle(style); settled = false }
        .onChange(of: settings.colour) { _, _ in settled = false }
        .onChange(of: settings.neonHex) { _, _ in settled = false }
        .onChange(of: settings.height) { _, _ in settled = false }
        .onChange(of: cover) { _, _ in settled = false }
        .onChange(of: songKey) { _, newKey in
            // An AutoMix blend that is running and brought this song in makes a sweep instead of a wipe.
            let window = player.blendWindow.flatMap { $0.incomingKey == newKey && $0.isRunning(at: Date()) ? $0 : nil }
            engine.songChanged(usesCover: settings.colour.usesCover, window: window)
            songMap = nil
            settled = false
        }
        // The song's map: fetched once per song (and remembered), never repeated. No map is fine.
        .task(id: "\(songKey)|\(wantsMap)") {
            guard wantsMap else { engine.setSongMap(nil); return }
            let map = await songInfo.quietMap(for: player.currentSong)
            if Task.isCancelled { return }
            songMap = map
            engine.setSongMap(map)
        }
        .onChange(of: player.isPlaying) { _, playing in if playing { settled = false } }
        .onChange(of: drawing) { _, _ in engine.resetClock(); settled = false }
        .onChange(of: measuring, initial: true) { _, on in EdgeAudio.setVisible(viewerID, on) }
        .onDisappear { EdgeAudio.setVisible(viewerID, false) }
    }
}
