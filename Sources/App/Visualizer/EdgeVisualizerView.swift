import SwiftUI

// The mini player edge visualizer, "Liquid bar": the top edge of the mini player bends up with the
// music, with a thin glowing rim, up to 36 points above the bar. Looks and maths: Sources/Core/EdgeViz.swift.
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
    var palette = EdgePalette.milk
    var resting = true      // paused music and everything settled: the timeline may stop
}

// Keeps the smoothed state between frames. A plain class (not observed): the timeline asks it for a
// frame each tick, and nothing else reads it.
@MainActor
final class EdgeVizEngine {
    private var state = EdgeState()
    private var director = EdgeVizDirector()
    private var fade = EdgeColourFade()
    private var last: Date?
    private var lastTick: UInt32 = 0
    private var lastTickAt = Date()
    // No new levels for this long (AirPlay, a tap that is not running) and the edge rests flat.
    private let staleAfter: TimeInterval = 0.4
    // The demo (-FakePlex) has no real sound to measure, so it makes up levels.
    private let demo = ProcessInfo.processInfo.arguments.contains("-FakePlex")

    func setStyle(_ style: EdgeVizStyle) { director.setStyle(style) }
    func songChanged() { director.songChanged() }
    // The clock starts again after a pause in drawing, so time away never counts.
    func resetClock() { last = nil }

    func frame(at date: Date, playing: Bool, intensity: Float, motion: EdgeVizMotion, palette: EdgePalette,
               reduceMotion: Bool) -> EdgeVizFrame {
        fade.setTarget(palette)
        if reduceMotion {
            // One calm still picture; the look and colour change at once.
            director.finishBlend()
            fade.finish()
            state = .still
        } else if date != last {
            let dt = Float(min(max(last.map { date.timeIntervalSince($0) } ?? 1.0 / 60.0, 0), 0.1))
            last = date
            var bands = [Float](repeating: 0, count: EdgeMath.bands)
            if playing {
                if demo {
                    bands = EdgeDemoLevels.bands(at: date.timeIntervalSinceReferenceDate)
                } else {
                    let latest = EdgeAudio.latest()
                    if latest.tick != lastTick {
                        lastTick = latest.tick
                        lastTickAt = date
                    }
                    if date.timeIntervalSince(lastTickAt) <= staleAfter { bands = latest.levels }
                }
            }
            state.step(bands: bands, playing: playing, dt: dt, intensity: intensity, motion: motion)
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
        out.resting = !playing && state.atRest && fade.isDone
        return out
    }
}

// The layer's measurements, worked out once from the bar's frame.
private struct EdgeLayerSize {
    let bar: CGRect
    var top: CGFloat { CGFloat(EdgeLiquid.headroom + EdgeLiquid.glowMargin) }   // layer top to bar top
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
        let reach = EdgeLiquid.headroom * 0.9
        let colMax = frame.columns.max() ?? 0
        let maxLift = max(colMax * reach, 3 + frame.breath * reach * 0.7, 6)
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
                    .float4(Float(p.right.r), Float(p.right.g), Float(p.right.b), 1),
                    .floatArray(frame.columns)))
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
        if edgeViz.settings.style != .off, !hidden, !lowPower.isOn, let track = player.currentTrack, let bar = barFrame.rect {
            if edgeViz.settings.colour == .milk {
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
    let bar: CGRect
    let songKey: String
    let cover: RGBColor?

    var body: some View {
        let size = EdgeLayerSize(bar: bar)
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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var lowPower = LowPowerWatcher.shared

    let songKey: String
    let cover: RGBColor?
    let size: EdgeLayerSize

    @State private var engine = EdgeVizEngine()
    @State private var viewerID = UUID()
    @State private var settled = false      // music is off and the edge has gone flat

    // Drawing at all: the app is in front.
    private var drawing: Bool { scenePhase == .active }
    // Measuring the sound: also only while music plays.
    private var measuring: Bool { drawing && player.isPlaying }
    private var timelinePaused: Bool { reduceMotion || (settled && !player.isPlaying) }

    var body: some View {
        let palette = EdgePalette.make(edgeViz.settings.colour, cover: cover)
        Group {
            if drawing {
                TimelineView(.animation(minimumInterval: lowPower.isOn ? 1.0 / 30.0 : 1.0 / 60.0, paused: timelinePaused)) { context in
                    let frame = engine.frame(at: context.date, playing: player.isPlaying,
                                             intensity: Float(edgeViz.settings.intensity),
                                             motion: edgeViz.settings.motion, palette: palette,
                                             reduceMotion: reduceMotion)
                    EdgeVizShaderView(frame: frame, intensity: Float(edgeViz.settings.intensity),
                                      size: size, lite: lowPower.isOn)
                        .onChange(of: frame.resting) { _, rest in settled = rest }
                }
            }
        }
        .onAppear { engine.setStyle(edgeViz.settings.style) }
        .onChange(of: edgeViz.settings.style) { _, style in engine.setStyle(style); settled = false }
        .onChange(of: edgeViz.settings.colour) { _, _ in settled = false }
        .onChange(of: cover) { _, _ in settled = false }
        .onChange(of: songKey) { _, _ in engine.songChanged(); settled = false }
        .onChange(of: player.isPlaying) { _, playing in if playing { settled = false } }
        .onChange(of: drawing) { _, _ in engine.resetClock(); settled = false }
        .onChange(of: measuring, initial: true) { _, on in EdgeAudio.setVisible(viewerID, on) }
        .onDisappear { EdgeAudio.setVisible(viewerID, false) }
    }
}
