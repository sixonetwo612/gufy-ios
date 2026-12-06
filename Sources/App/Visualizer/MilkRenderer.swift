import Metal
import QuartzCore

// Draws the Milk picture with Metal (the GPU half of the desktop's milk.rs; the shaders are in Milk.metal).
// One frame is:
//   1. warp: the last frame, moved and faded a little, into the other of two ping-pong pictures
//   2. the seeds: shapes that copy the last frame, shapes that blend, shapes that add (all vertex lists from the engine)
//   3. composite: the finished picture, toned with the cover's colours, onto the screen
// Nothing is made until the first frame is drawn, and `release()` gives the big pictures back.
// Only the main thread calls into this.
@MainActor
final class MilkRenderer {
    // The most corners one frame may draw (the desktop's cap of 60,000 triangles).
    static let maxVertices = 60_000 * 3
    private static let vertexStride = 32          // MilkVertex: pos 8, uv 8, colour 16
    private static let pictureFormat = MTLPixelFormat.rgba16Float
    static let screenFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    private let queue: MTLCommandQueue

    // Built on the first frame, then kept.
    private var warpPipe: MTLRenderPipelineState?
    private var copyPipe: MTLRenderPipelineState?
    private var coverPipe: MTLRenderPipelineState?
    private var blendPipe: MTLRenderPipelineState?
    private var addPipe: MTLRenderPipelineState?
    private var compPipe: MTLRenderPipelineState?
    private var pipelinesFailed = false

    // The two pictures. `front` is the last finished frame.
    private var pictures: [MTLTexture] = []
    private var front = 0
    private var needsClear = true
    private(set) var pictureSize = (width: 0, height: 0)

    private var palette: MTLTexture?
    // The current song's cover as a square picture, made once per song (nil when there is none).
    private var coverTexture: MTLTexture?
    var hasCover: Bool { coverTexture != nil }

    // A small ring of vertex buffers, so the CPU never writes one the GPU is still reading.
    private var vertexBuffers = [MTLBuffer?](repeating: nil, count: 3)
    private var ringIndex = 0
    private let inFlight = DispatchSemaphore(value: 3)

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
    }

    // MARK: things the model hands over

    // The colour loop (256 x 1, RGBA8). Replaced whenever the cover changes.
    func setPalette(_ bytes: [UInt8]) {
        let width = MilkPalette.loopSteps
        guard bytes.count >= width * 4 else { return }
        if palette == nil {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: 1, mipmapped: false)
            desc.usage = .shaderRead
            palette = device.makeTexture(descriptor: desc)
        }
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            palette?.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0, withBytes: base, bytesPerRow: width * 4)
        }
    }

    // The cover as a square picture (RGBA8, `side` x `side`), uploaded once per song. nil or bad bytes: no cover.
    func setCover(_ bytes: [UInt8]?, side: Int) {
        guard let bytes = bytes, side > 0, bytes.count >= side * side * 4 else {
            coverTexture = nil
            return
        }
        if coverTexture == nil || coverTexture?.width != side {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: false)
            desc.usage = .shaderRead
            coverTexture = device.makeTexture(descriptor: desc)
        }
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            coverTexture?.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: base,
                                  bytesPerRow: side * 4)
        }
    }

    // Makes the two pictures this size (does nothing when they already are). New pictures start black.
    func setPictureSize(_ size: (width: Int, height: Int)) {
        if pictures.count == 2 && size == pictureSize { return }
        pictureSize = size
        pictures = []
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pictureFormat, width: size.width,
                                                            height: size.height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        for _ in 0..<2 {
            if let texture = device.makeTexture(descriptor: desc) { pictures.append(texture) }
        }
        if pictures.count < 2 { pictures = [] }
        front = 0
        needsClear = true
    }

    // Gives back the pictures and the vertex buffers (the view has been away a while).
    func release() {
        pictures = []
        pictureSize = (0, 0)
        vertexBuffers = [MTLBuffer?](repeating: nil, count: 3)
        needsClear = true
    }

    // MARK: drawing

    // Draws one frame to the layer. `uniforms` and `draw` come straight from the engine.
    func render(uniforms: [Float], draw: MilkDraw, to layer: CAMetalLayer) {
        buildPipelinesIfNeeded()
        guard !pipelinesFailed, pictures.count == 2, uniforms.count >= 116 else { return }
        if palette == nil { setPalette([UInt8](repeating: 255, count: MilkPalette.loopSteps * 4)) }
        guard let palette = palette else { return }
        // Still three frames in flight? Skip this one instead of waiting.
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let gate = inFlight
        commands.addCompletedHandler(Self.signaller(gate))

        // The very first frame (or after the pictures were remade): both start black.
        if needsClear {
            for picture in pictures { clear(picture, with: commands) }
            needsClear = false
        }

        let last = pictures[front]
        let next = pictures[1 - front]
        let counts = pack(draw)

        // 1 + 2: warp the last frame into `next`, then draw the seeds over it.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = next
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        if let encoder = commands.makeRenderCommandEncoder(descriptor: pass), let warpPipe = warpPipe {
            encoder.setRenderPipelineState(warpPipe)
            setUniforms(uniforms, on: encoder)
            encoder.setFragmentTexture(last, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if counts.total > 0, let buffer = vertexBuffers[ringIndex] {
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                encoder.setFragmentTexture(last, index: 0)
                var start = 0
                if counts.copied > 0, let pipe = copyPipe {
                    encoder.setRenderPipelineState(pipe)
                    encoder.drawPrimitives(type: .triangle, vertexStart: start, vertexCount: counts.copied)
                }
                start += counts.copied
                // The cover pieces sit at the end of the buffer; they are drawn here, over the copies.
                if counts.cover > 0, let pipe = coverPipe, let cover = coverTexture {
                    encoder.setRenderPipelineState(pipe)
                    encoder.setFragmentTexture(cover, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: counts.copied + counts.blended + counts.additive,
                                           vertexCount: counts.cover)
                }
                if counts.blended > 0, let pipe = blendPipe {
                    encoder.setRenderPipelineState(pipe)
                    encoder.drawPrimitives(type: .triangle, vertexStart: start, vertexCount: counts.blended)
                }
                start += counts.blended
                if counts.additive > 0, let pipe = addPipe {
                    encoder.setRenderPipelineState(pipe)
                    encoder.drawPrimitives(type: .triangle, vertexStart: start, vertexCount: counts.additive)
                }
            }
            encoder.endEncoding()
        }

        // 3: the finished picture to the screen.
        let screen = MTLRenderPassDescriptor()
        screen.colorAttachments[0].texture = drawable.texture
        screen.colorAttachments[0].loadAction = .dontCare
        screen.colorAttachments[0].storeAction = .store
        if let encoder = commands.makeRenderCommandEncoder(descriptor: screen), let compPipe = compPipe {
            encoder.setRenderPipelineState(compPipe)
            setUniforms(uniforms, on: encoder)
            encoder.setFragmentTexture(next, index: 0)
            encoder.setFragmentTexture(palette, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        commands.present(drawable)
        commands.commit()

        front = 1 - front
        ringIndex = (ringIndex + 1) % vertexBuffers.count
    }

    // MARK: inside

    // Made outside the main actor on purpose: the GPU calls it from another thread.
    nonisolated private static func signaller(_ gate: DispatchSemaphore) -> MTLCommandBufferHandler {
        return { _ in gate.signal() }
    }

    private func setUniforms(_ uniforms: [Float], on encoder: MTLRenderCommandEncoder) {
        uniforms.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                encoder.setFragmentBytes(base, length: 116 * MemoryLayout<Float>.size, index: 0)
            }
        }
    }

    private func clear(_ texture: MTLTexture, with commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
    }

    // Copies the three vertex lists one after the other into this frame's buffer (grown when needed), cut to
    // the cap and to whole triangles. Returns how many corners of each kind were kept.
    private func pack(_ draw: MilkDraw) -> (copied: Int, blended: Int, additive: Int, cover: Int, total: Int) {
        var room = Self.maxVertices
        func take(_ list: [MilkVertex]) -> Int {
            let whole = min(list.count, room) / 3 * 3
            room -= whole
            return whole
        }
        let copied = take(draw.copied)
        let blended = take(draw.blended)
        let additive = take(draw.additive)
        // No cover texture, nothing to draw for it.
        let cover = coverTexture == nil ? 0 : take(draw.cover)
        let total = copied + blended + additive + cover
        if total == 0 { return (0, 0, 0, 0, 0) }

        let needed = total * Self.vertexStride
        var buffer = vertexBuffers[ringIndex]
        if buffer == nil || buffer!.length < needed {
            // Grow with some spare room, so it is not remade every frame.
            let size = min(Self.maxVertices * Self.vertexStride, max(needed * 2, 4096 * Self.vertexStride))
            buffer = device.makeBuffer(length: size, options: .storageModeShared)
            vertexBuffers[ringIndex] = buffer
        }
        guard let target = buffer?.contents() else { return (0, 0, 0, 0, 0) }
        var offset = 0
        func copy(_ list: [MilkVertex], _ count: Int) {
            if count == 0 { return }
            list.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    (target + offset).copyMemory(from: base, byteCount: count * Self.vertexStride)
                }
            }
            offset += count * Self.vertexStride
        }
        copy(draw.copied, copied)
        copy(draw.blended, blended)
        copy(draw.additive, additive)
        copy(draw.cover, cover)
        return (copied, blended, additive, cover, total)
    }

    // The pipelines are made once, on the first frame.
    private func buildPipelinesIfNeeded() {
        if warpPipe != nil || pipelinesFailed { return }
        guard let library = device.makeDefaultLibrary() else { pipelinesFailed = true; return }

        let vertices = MTLVertexDescriptor()
        vertices.attributes[0].format = .float2
        vertices.attributes[0].offset = 0
        vertices.attributes[0].bufferIndex = 0
        vertices.attributes[1].format = .float2
        vertices.attributes[1].offset = 8
        vertices.attributes[1].bufferIndex = 0
        vertices.attributes[2].format = .float4
        vertices.attributes[2].offset = 16
        vertices.attributes[2].bufferIndex = 0
        vertices.layouts[0].stride = Self.vertexStride
        vertices.layouts[0].stepFunction = .perVertex

        enum Blend { case none, alpha, additive }
        func make(_ vertex: String, _ fragment: String, format: MTLPixelFormat, blend: Blend,
                  vertexDescriptor: MTLVertexDescriptor? = nil) -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.vertexDescriptor = vertexDescriptor
            let colour = desc.colorAttachments[0]!
            colour.pixelFormat = format
            if blend != .none {
                colour.isBlendingEnabled = true
                colour.rgbBlendOperation = .add
                colour.alphaBlendOperation = .add
                colour.sourceRGBBlendFactor = .sourceAlpha
                colour.destinationRGBBlendFactor = blend == .additive ? .one : .oneMinusSourceAlpha
                colour.sourceAlphaBlendFactor = .one
                colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                colour.writeMask = [.red, .green, .blue]       // the picture's own alpha stays as it is
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        warpPipe = make("vs_full", "fs_warp", format: Self.pictureFormat, blend: .none)
        copyPipe = make("vs_seed", "fs_seed_copy", format: Self.pictureFormat, blend: .alpha, vertexDescriptor: vertices)
        blendPipe = make("vs_seed", "fs_seed", format: Self.pictureFormat, blend: .alpha, vertexDescriptor: vertices)
        addPipe = make("vs_seed", "fs_seed", format: Self.pictureFormat, blend: .additive, vertexDescriptor: vertices)
        coverPipe = make("vs_seed", "fs_seed_cover", format: Self.pictureFormat, blend: .alpha, vertexDescriptor: vertices)
        compPipe = make("vs_full", "fs_comp", format: Self.screenFormat, blend: .none)
        if warpPipe == nil || copyPipe == nil || blendPipe == nil || addPipe == nil || coverPipe == nil || compPipe == nil {
            pipelinesFailed = true
            warpPipe = nil
        }
    }
}
