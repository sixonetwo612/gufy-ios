import Foundation

// The colour loop the Milk picture takes all its colours from: a port of the desktop's viz_palette.rs.
// TODO(milk-core): stub until the port lands.
enum MilkPalette {
    static let loopSteps = 256

    // The desktop's ColourTuning, same fields and defaults.
    struct Tuning: Equatable, Codable {
        var saturation: Float = 1
        var brightness: Float = 1
        var contrast: Float = 1
        var hue: Float = 0
    }

    // The cover's main colours (desktop `main_colours`): `pixels` are RGB, usually a 48×48 thumbnail.
    static func mainColours(_ pixels: [SIMD3<UInt8>], most: Int = 9) -> [SIMD3<UInt8>] { [] }

    // The loop: loopSteps × RGBA8 bytes (desktop `loop_of`). All white when there are no colours.
    static func loop(_ colours: [SIMD3<UInt8>], tuning: Tuning = Tuning()) -> [UInt8] {
        [UInt8](repeating: 255, count: loopSteps * 4)
    }
}
