import Foundation

// Full-screen Milk visualizer (Phase 8B): the hand-over between the engine and the drawing.
// Ported from the desktop player (secret_player: milk.rs, milk_presets.rs, viz_palette.rs, visualizer.rs, milk.wgsl).
//  - Engine (plain maths, unit tested): Sources/Core/MilkEngine.swift, MilkPresets.swift, MilkPalette.swift.
//  - Drawing (Metal): Sources/App/Visualizer/Milk*.swift and Milk.metal.
// Picture space: x from -aspect to +aspect, y from -1 (bottom) to +1 (top), so a circle is round. The desktop
// fixed aspect at 16/9; on the phone it is the screen's shape (portrait is about 0.46), and presets must read
// `aspect` wherever the desktop used its ASPECT constant, so every preset fits any shape.

// One corner of a shape or wave, as the GPU reads it: 32 bytes, the same as `MilkVertex` in Milk.metal.
// `pos` is already in clip space (-1...1 both ways), like the desktop's `clip()`.
struct MilkVertex: Equatable {
    var pos: SIMD2<Float>
    var uv: SIMD2<Float>
    var colour: SIMD4<Float>
}

// What one frame draws over the warped last frame, in this order (desktop `Draw`):
// `copied` samples the last frame (fs_seed_copy), `blended` uses alpha blending (fs_seed), `additive` adds.
struct MilkDraw: Equatable {
    var copied: [MilkVertex] = []
    var blended: [MilkVertex] = []
    var additive: [MilkVertex] = []
    // Pieces of the cover picture itself (drawn after `copied`, before `blended`). Empty for most looks.
    var cover: [MilkVertex] = []
}

// How much work the picture is. The long side of the picture in pixels; the short side follows the view's shape.
enum MilkQuality: String, CaseIterable, Codable {
    case low, medium, high

    var longSide: Int {
        switch self {
        case .low: return 480
        case .medium: return 640
        case .high: return 960
        }
    }

    var displayName: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    // The picture size for a view of this shape (width / height). Both sides are even and at least 16.
    // Examples: medium, aspect 9/16 → (360, 640); medium, aspect 16/9 → (640, 360); low, aspect 1 → (480, 480).
    func size(aspect: Float) -> (width: Int, height: Int) {
        func even(_ v: Float) -> Int { max(16, Int((v / 2).rounded()) * 2) }
        let long = Float(longSide)
        if aspect >= 1 { return (longSide, even(long / aspect)) }
        return (even(long * aspect), longSide)
    }
}

// What the listener can change, on top of each preset's own look (desktop `Feel`, same defaults).
struct MilkFeel: Equatable, Codable {
    var trails: Float = 0.5     // how long trails last, 0...1, a half keeps what the preset chose
    var warp: Float = 1
    var motion: Float = 1
    var wave: Float = 1
    var echo: Float = 0
    var punch: Float = 1
    var speed: Float = 1
    var reactivity: Float = 1
}

// The music for one frame, measured on the audio thread (desktop `visualizer.rs`).
struct MilkInput: Equatable {
    static let waveLength = 512
    // Low (bands 0-1), mid (2-4) and treble (5-7): summed linear amplitudes, as the desktop's `energies`.
    var energies: SIMD3<Float> = .zero
    // The 8 band levels, 0...1 ((dB + 56) / 44, clamped), bands at 60, 150, 350, 800, 1800, 4000, 8000, 14000 Hz.
    var bands: [Float] = Array(repeating: 0, count: 8)
    // The last `waveLength` samples of each side, -1...1. Zeros when there is no sound.
    var left: [Float] = Array(repeating: 0, count: MilkInput.waveLength)
    var right: [Float] = Array(repeating: 0, count: MilkInput.waveLength)
}

// A preset's name and one-line tip, for the picker. The preset bodies live in MilkPresets.swift.
struct MilkPresetInfo: Equatable {
    var name: String
    var tip: String
}

// The engine's surface. MilkEngine (MilkEngine.swift) conforms; the drawing code only uses this.
protocol MilkEngineAPI: AnyObject {
    // The shader's uniform block, in Milk.metal's order: 2 warps (A and B) of 12 float4 each, then 5 float4
    // (ctl, size, comp, tone, pal). 116 floats in all (desktop UNIFORM_WORDS).
    static var uniformWords: Int { get }
    // Every preset, in the desktop's order (70).
    static var presets: [MilkPresetInfo] { get }

    // `selected` is clamped into the preset list. `aspect` is width / height of the picture.
    init(selected: Int, aspect: Float, size: (width: Int, height: Int))
    var selected: Int { get }
    var aspect: Float { get set }
    func setSize(_ size: (width: Int, height: Int))
    // Starts a soft cut to this preset over `transitionSeconds` (desktop `select`).
    func select(_ index: Int)
    var transitionSeconds: Float { get set }   // default 2.5

    // Moves one frame on: `dt` in seconds (clamped to 1/240...0.1 inside), `colours` is the palette loop
    // (MilkPalette.loopSteps × RGBA8 bytes). Afterwards `draw` and `uniforms` hold this frame.
    func step(dt: Float, input: MilkInput, colours: [UInt8], feel: MilkFeel)
    var draw: MilkDraw { get }
    var uniforms: [Float] { get }   // count == uniformWords
}
