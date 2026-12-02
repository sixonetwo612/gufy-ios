import Foundation

// The Milk engine: a port of the desktop's milk.rs (everything before the GPU part, which is Milk.metal
// and MilkRenderer.swift here). Each frame starts as the last frame, zoomed, turned, warped and faded a
// little, and only then is the music drawn over it, so what is drawn leaves trails that flow.
// TODO(milk-core): stub until the port lands. It compiles and draws nothing.
final class MilkEngine: MilkEngineAPI {
    static let uniformWords = 116
    static let presets: [MilkPresetInfo] = []

    private(set) var selected: Int
    var aspect: Float
    var transitionSeconds: Float = 2.5
    private(set) var draw = MilkDraw()
    private(set) var uniforms = [Float](repeating: 0, count: MilkEngine.uniformWords)
    private var size: (width: Int, height: Int)

    init(selected: Int, aspect: Float, size: (width: Int, height: Int)) {
        self.selected = max(0, selected)
        self.aspect = aspect
        self.size = size
    }

    func setSize(_ size: (width: Int, height: Int)) { self.size = size }

    func select(_ index: Int) { selected = max(0, index) }

    func step(dt: Float, input: MilkInput, colours: [UInt8], feel: MilkFeel) {}
}
