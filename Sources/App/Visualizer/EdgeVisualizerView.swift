import SwiftUI

// The mini player edge visualizer: a thin milky line along the top edge of the mini player that bends
// and moves to the beat. Looks and maths: Sources/Core/EdgeViz.swift. The pixels are drawn by the
// colour effect in EdgeViz.metal (a port of the desktop player's shader).
//
// Battery rules: it draws only while the app is in front, Low Power Mode is off and the mini player
// is on screen; the sound is measured only then too (see EdgeAudio). When music stops and the line
// has settled flat, the timeline pauses, so nothing runs while idle. No timers, no polling.

// How far the line may rise above the bar's top edge, and reach down into it (points).
private let edgeRise: CGFloat = 22
private let edgeDip: CGFloat = 6

// What one frame draws.
struct EdgeVizFrame {
    var styleA: Float = 0
    var styleB: Float = 0
    var mix: Float = 1
    var columns = [Float](repeating: 0, count: EdgeMath.columns)
    var breath: Float = 0
    var phase: Float = 0
    var resting = true      // paused music and everything settled: the timeline may stop
}

// Keeps the smoothed state between frames. A plain class (not observed): the timeline asks it for a
// frame each tick, and nothing else reads it.
@MainActor
final class EdgeVizEngine {
    private var state = EdgeState()
    private var director = EdgeVizDirector()
    private var last: Date?
    private var lastTick: UInt32 = 0
    private var lastTickAt = Date()
    // No new levels for this long (AirPlay, a tap that is not running) and the line rests flat.
    private let staleAfter: TimeInterval = 0.4

    func setStyle(_ style: EdgeVizStyle) { director.setStyle(style) }
    func songChanged() { director.songChanged() }
    // The clock starts again after a pause in drawing, so time away never counts.
    func resetClock() { last = nil }

    func frame(at date: Date, playing: Bool, intensity: Float, reduceMotion: Bool) -> EdgeVizFrame {
        if reduceMotion {
            // One calm still picture; the look changes at once.
            director.finishBlend()
            state = .still
        } else if date != last {
            let dt = Float(min(max(last.map { date.timeIntervalSince($0) } ?? 1.0 / 60.0, 0), 0.1))
            last = date
            var bands = [Float](repeating: 0, count: EdgeMath.bands)
            if playing {
                let latest = EdgeAudio.latest()
                if latest.tick != lastTick {
                    lastTick = latest.tick
                    lastTickAt = date
                }
                if date.timeIntervalSince(lastTickAt) <= staleAfter { bands = latest.levels }
            }
            state.step(bands: bands, playing: playing, dt: dt, intensity: intensity)
            director.advance(by: dt)
        }
        var out = EdgeVizFrame()
        out.styleA = director.blend.from.shaderIndex
        out.styleB = director.blend.to.shaderIndex
        out.mix = director.blend.weight
        out.columns = state.columns
        out.breath = state.breath
        out.phase = state.phase
        out.resting = !playing && state.atRest
        return out
    }
}

// The line itself, for one frame.
private struct EdgeVizShaderView: View {
    let frame: EdgeVizFrame
    let intensity: Float
    let tint: RGBColor?

    var body: some View {
        let t = tint.map { CoverColorMath.towardWhite($0, amount: 0.25) }
        let tr = Float(t?.r ?? 0), tg = Float(t?.g ?? 0), tb = Float(t?.b ?? 0)
        let ta: Float = t == nil ? 0 : 1
        Rectangle()
            .fill(Color.white)
            .visualEffect { content, proxy in
                content.colorEffect(ShaderLibrary.edgeViz(
                    .float2(proxy.size),
                    .float(frame.styleA), .float(frame.styleB), .float(frame.mix),
                    .float(intensity), .float(frame.phase), .float(frame.breath), .float(Float(edgeRise)),
                    .float4(tr, tg, tb, ta),
                    .floatArray(frame.columns)))
            }
    }
}

// The overlay for the mini player's top edge. Does nothing (and works out nothing) while the setting is Off.
struct EdgeVisualizerOverlay: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    let track: Track

    var body: some View {
        if edgeViz.settings.style != .off {
            if edgeViz.settings.tint {
                CoverTintReader(thumb: track.thumb, title: track.album) { tint in
                    EdgeVisualizerView(songKey: track.key, tint: tint)
                }
            } else {
                EdgeVisualizerView(songKey: track.key, tint: nil)
            }
        }
    }
}

struct EdgeVisualizerView: View {
    @EnvironmentObject private var edgeViz: EdgeVizModel
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var lowPower = LowPowerWatcher.shared

    let songKey: String
    let tint: RGBColor?

    @State private var engine = EdgeVizEngine()
    @State private var viewerID = UUID()
    @State private var settled = false      // music is off and the line has gone flat

    // Drawing at all: in front, and not in Low Power Mode.
    private var drawing: Bool { scenePhase == .active && !lowPower.isOn }
    // Measuring the sound: also only while music plays.
    private var measuring: Bool { drawing && player.isPlaying }
    private var timelinePaused: Bool { reduceMotion || (settled && !player.isPlaying) }

    var body: some View {
        Group {
            if drawing {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: timelinePaused)) { context in
                    let frame = engine.frame(at: context.date, playing: player.isPlaying,
                                             intensity: Float(edgeViz.settings.intensity), reduceMotion: reduceMotion)
                    EdgeVizShaderView(frame: frame, intensity: Float(edgeViz.settings.intensity), tint: tint)
                        .onChange(of: frame.resting) { _, rest in settled = rest }
                }
            }
        }
        .frame(height: edgeRise + edgeDip)
        .offset(y: -edgeRise)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { engine.setStyle(edgeViz.settings.style) }
        .onChange(of: edgeViz.settings.style) { _, style in engine.setStyle(style); settled = false }
        .onChange(of: songKey) { _, _ in engine.songChanged(); settled = false }
        .onChange(of: player.isPlaying) { _, playing in if playing { settled = false } }
        .onChange(of: drawing) { _, _ in engine.resetClock(); settled = false }
        .onChange(of: measuring, initial: true) { _, on in EdgeAudio.setVisible(viewerID, on) }
        .onDisappear { EdgeAudio.setVisible(viewerID, false) }
    }
}
