import Foundation

// The Milk engine: a port of the desktop's milk.rs (everything before the GPU part, which is Milk.metal
// and MilkRenderer.swift here). Each frame starts as the last frame, zoomed, turned, warped and faded a
// little, and only then is the music drawn over it, so what is drawn leaves trails that flow.
// The look is "after MilkDrop"; the code here is our own port of the desktop player's own engine.
// One change from the desktop: the picture's shape (`aspect`) is set by the screen, not fixed at 16:9.

// MARK: small helpers (Rust's casts and remainders, which Swift does not have)

// A float turned into a whole number the way Rust's `as u32` does: nothing below 0, nothing absurd, NaN is 0.
@inline(__always)
func milkWhole(_ x: Float) -> Int {
    if x.isNaN || x <= 0 { return 0 }
    if x >= 4_000_000_000 { return 4_000_000_000 }
    return Int(x)
}

// Rust's `rem_euclid` for floats: the remainder is never negative.
@inline(__always)
func milkRem(_ x: Float, _ y: Float) -> Float {
    let r = fmodf(x, y)
    return r < 0 ? r + abs(y) : r
}

// The part after the point, as Rust's `fract` (keeps the sign).
@inline(__always)
func milkFract(_ x: Float) -> Float {
    x - x.rounded(.towardZero)
}

// MARK: the music as a preset sees it

// What the music is doing, relative to what it has been doing, as MilkDrop reads it: 1 is usual, and a
// big bass hit might be 2.
struct MilkMusic {
    var time: Float = 0
    var dt: Float = 1.0 / 30.0
    var frame: UInt64 = 0
    var bass: Float = 1
    var mid: Float = 1
    var treb: Float = 1
    var bassAtt: Float = 1
    var midAtt: Float = 1
    var trebAtt: Float = 1
    // Jumps to 1 on a beat and falls away.
    var kick: Float = 0
    // True for the one frame a beat lands on.
    var beat = false
    var bands = [Float](repeating: 0, count: 8)
    var left = [Float](repeating: 0, count: MilkInput.waveLength)
    var right = [Float](repeating: 0, count: MilkInput.waveLength)
}

// How the three parts of the music are followed, from one frame to the next, kept going whichever preset is on.
struct MilkHearing {
    var avg = SIMD3<Float>(repeating: 0)
    var longAvg = SIMD3<Float>(repeating: 0)
    var frames: UInt64 = 0
    var sinceBeat: Float = 0

    // MilkDrop's reading, with its rates adjusted for the frame rate as it does.
    mutating func hear(_ energies: SIMD3<Float>, dt: Float) -> (now: SIMD3<Float>, held: SIMD3<Float>) {
        var now = SIMD3<Float>(repeating: 1)
        var held = SIMD3<Float>(repeating: 1)
        let toFps = 30 * dt
        for at in 0..<3 {
            let imm = energies[at]
            var rate: Float = imm > avg[at] ? 0.2 : 0.5
            rate = powf(rate, toFps)
            avg[at] = avg[at] * rate + imm * (1 - rate)
            rate = frames < 50 ? 0.9 : 0.992
            rate = powf(rate, toFps)
            longAvg[at] = longAvg[at] * rate + imm * (1 - rate)
            if abs(longAvg[at]) >= 1e-4 {
                now[at] = imm / longAvg[at]
                held[at] = avg[at] / longAvg[at]
            }
        }
        frames += 1
        return (now, held)
    }
}

// MARK: how a preset wants the next frame made

// MilkDrop's names, where it has one, per frame at 30 frames a second, which the engine turns into
// whatever the frame rate is.
struct MilkLook {
    var zoom: Float = 1
    var zoomExp: Float = 1
    var rot: Float = 0
    var warp: Float = 0
    var warpSpeed: Float = 1
    var warpScale: Float = 1
    var cx: Float = 0.5
    var cy: Float = 0.5
    var dx: Float = 0
    var dy: Float = 0
    var sx: Float = 1
    var sy: Float = 1
    var decay: Float = 0.98
    var blur: Float = 0
    var sharpen: Float = 0
    // Zoom and rotation that change with the distance from the centre and with the angle: size, how many, where.
    var zoomRad = SIMD3<Float>(repeating: 0)
    var rotRad = SIMD3<Float>(repeating: 0)
    var zoomAng = SIMD3<Float>(repeating: 0)
    var rotAng = SIMD3<Float>(repeating: 0)
    // Drift that changes across the picture: size, how many, where.
    var driftX = SIMD3<Float>(repeating: 0)
    var driftY = SIMD3<Float>(repeating: 0)
    var hueDrift: Float = 0
    var satDrift: Float = 0
    // Kaleidoscope segments (0 for none) and its turn.
    var fold: Float = 0
    var foldRot: Float = 0
    // Mirrors carry on only the left half and the upper half of the last frame.
    var mirrorX = false
    var mirrorY = false
    var tile: Float = 0
    var gamma: Float = 1
    var echoZoom: Float = 1
    var echoAlpha: Float = 0
    var echoOrient: UInt32 = 0
    var brighten = false
    var darken = false
    var solarize = false
    var invert = false
    // How much of the picture's brightness is mapped straight onto the cover's colours, and where in them it starts.
    var paletteMap: Float = 0
    var paletteFrom: Float = 0
    var saturation: Float = 1
    var vignette: Float = 0

    static let wordsPerWarp = 12 * 4

    // Frames at 30 a second made into this frame's share of them: the 48 floats of one warp block.
    func pack(k: Float, warpClock t: Float, feel: MilkFeel) -> [Float] {
        let motion = feel.motion
        let zoomNow: Float = 1 + (zoom - 1) * motion * k
        func scaled(_ wave: SIMD3<Float>, _ by: Float) -> SIMD3<Float> {
            SIMD3<Float>(wave.x * by * k, wave.y, wave.z)
        }
        let zr = scaled(zoomRad, motion), rr = scaled(rotRad, motion)
        let za = scaled(zoomAng, motion), ra = scaled(rotAng, motion)
        let wx = scaled(driftX, motion), wy = scaled(driftY, motion)
        let f0: Float = 11.68 + 4.0 * cosf(t * 1.413 + 10.0)
        let f1: Float = 8.77 + 3.0 * cosf(t * 1.113 + 7.0)
        let f2: Float = 10.54 + 3.0 * cosf(t * 1.233 + 3.0)
        let f3: Float = 11.49 + 4.0 * cosf(t * 0.933 + 5.0)
        // Half is what the preset chose. Above that trails last longer, and below it they go sooner.
        let trailFactor: Float = feel.trails >= 0.5 ? 1 - (feel.trails - 0.5) * 1.9 : 1 + (0.5 - feel.trails) * 6
        let gone: Float = (1 - min(max(decay, 0), 1)) * trailFactor
        let decayNow = powf(min(max(1 - gone, 0), 1), k)
        var w = [Float](repeating: 0, count: MilkLook.wordsPerWarp)
        w[0] = zoomNow
        w[1] = zoomExp
        w[2] = rot * motion * k
        w[3] = warp * feel.warp * k
        w[4] = cx
        w[5] = cy
        w[6] = dx * motion * k
        w[7] = dy * motion * k
        w[8] = sx
        w[9] = sy
        w[10] = decayNow
        w[11] = blur
        w[12] = zr.x; w[13] = zr.y; w[14] = zr.z; w[15] = 0
        w[16] = rr.x; w[17] = rr.y; w[18] = rr.z; w[19] = 0
        w[20] = za.x; w[21] = za.y; w[22] = za.z; w[23] = 0
        w[24] = ra.x; w[25] = ra.y; w[26] = ra.z; w[27] = 0
        w[28] = wx.x; w[29] = wx.y; w[30] = wx.z
        w[31] = wy.x; w[32] = wy.y; w[33] = wy.z
        w[34] = hueDrift * k
        w[35] = satDrift * k
        w[36] = fold
        w[37] = foldRot
        w[38] = mirrorX ? 1 : 0
        w[39] = mirrorY ? 1 : 0
        w[40] = t
        w[41] = 1 / max(warpScale, 0.01)
        w[42] = tile
        w[43] = sharpen * k
        w[44] = f0; w[45] = f1; w[46] = f2; w[47] = f3
        return w
    }
}

// MARK: what gets drawn

// A simple waveform, as MilkDrop's menu has them. The fields are in this order so a preset can leave
// any of them out.
struct MilkWave {
    // The modes are MilkDrop's own: a circle, a spiral, two nebulas, a script, a complex-number bloom,
    // one line or two at an angle, and the spectrum.
    var mode = 0
    // Where in the cover's colours it is.
    var hue: Float = 0
    var alpha: Float = 0.8
    var scale: Float = 1
    var smoothing: Float = 0.7
    // What its mode does with it: how big a circle, or the angle of a line.
    var param: Float = 0
    var x: Float = 0
    var y: Float = 0
    var width: Float = 0.006
    var additive = true
    var dots = false
}

// The shape two presets share the picture in. The raw value is what the shader reads.
enum MilkPattern: Int {
    case whole = 0, circle, plasma, side, diagonal, checker, stripes
}

// What a preset's frame is.
typealias MilkBody = @Sendable (MilkFrame) -> Void

// One visualizer: a preset, or two shown together (as MilkDrop3's double presets are).
struct MilkPreset: Sendable {
    var name: String
    var tip: String
    var first: MilkBody
    var second: (body: MilkBody, pattern: MilkPattern)?
}

// How the warp shader reckons the picture's shape. Milk.metal does the same sums (milk_aspect and the radius in
// milk_warped); this copy is here so they can be tested. The shader gets aspect x and aspect y and uses their ratio.
enum MilkAspect {
    // Width over height from the two aspect numbers sent to the shader.
    static func shape(aspectX: Float, aspectY: Float) -> Float { aspectX / aspectY }

    // 0 in the middle, 1 in the corners, for a picture of this shape. (x, y) is in picture space: x from
    // -aspect to +aspect, y from -1 to 1.
    static func warpRadius(x: Float, y: Float, aspect: Float) -> Float {
        (x * x + y * y).squareRoot() / (aspect * aspect + 1).squareRoot()
    }
}

// What a preset has to work with for one frame. A class so the presets can draw into it without copying.
final class MilkFrame {
    static let mostVertices = 60_000

    var music = MilkMusic()
    var look = MilkLook()
    var draw = MilkDraw()
    // The picture's shape, width / height.
    var aspect: Float = 16.0 / 9.0
    // True while the renderer holds the cover picture as a texture (the cover looks need it).
    var hasCover = false
    fileprivate var colours: [UInt8] = []
    fileprivate var fade: Float = 1
    fileprivate var waveScale: Float = 1
    fileprivate var punch: Float = 1
    // A cheap sequence, the same from run to run, for scattering things.
    fileprivate var seed: UInt32 = 0x2545_F491
    // Work space kept between calls so a frame does not make new lists.
    private var smoothLeft = [Float](repeating: 0, count: MilkInput.waveLength)
    private var smoothRight = [Float](repeating: 0, count: MilkInput.waveLength)
    private var points: [(Float, Float)] = []
    private var second: [(Float, Float)] = []
    private var ringPoints = [(Float, Float)](repeating: (0, 0), count: 129)

    // In the picture's own terms: x from -aspect to aspect, y from -1 to 1 going up, so a circle is round.
    @inline(__always)
    private func clip(_ x: Float, _ y: Float) -> SIMD2<Float> {
        SIMD2<Float>(x / aspect, y)
    }

    // A colour from the cover's loop.
    func colour(_ h: Float) -> SIMD3<Float> {
        let steps = MilkPalette.loopSteps
        if colours.count < steps * 4 { return SIMD3<Float>(1, 1, 1) }
        let at = milkWhole(milkRem(h, 1) * Float(steps)) % steps
        return SIMD3<Float>(Float(colours[at * 4]) / 255, Float(colours[at * 4 + 1]) / 255, Float(colours[at * 4 + 2]) / 255)
    }

    // The next random number, from 0 to 1.
    func random() -> Float {
        var x = seed
        x ^= x << 13
        x ^= x >> 17
        x ^= x << 5
        seed = x
        return Float(x >> 8) / 16_777_216
    }

    // How big things jump on a beat right now, at what the listener has asked for.
    func kick() -> Float {
        music.kick * punch
    }

    // The level of a part of the spectrum, from 0 at the bottom to 1 at the top.
    func level(_ at: Float) -> Float {
        let place = min(max(at, 0), 0.999) * 7
        let low = milkWhole(place)
        let t = place - Float(low)
        return music.bands[low] * (1 - t) + music.bands[min(low + 1, 7)] * t
    }

    @inline(__always)
    private func listCount(_ additive: Bool) -> Int {
        additive ? draw.additive.count : draw.blended.count
    }

    @inline(__always)
    private func push(_ vertex: MilkVertex, _ additive: Bool) {
        if additive { draw.additive.append(vertex) } else { draw.blended.append(vertex) }
    }

    // A line through some points in one colour. It is one ribbon, so its joins do not double up when added.
    func line(_ pts: [(Float, Float)], _ colour: SIMD3<Float>, _ alpha: Float, _ width: Float, _ additive: Bool) {
        lineOf(pts, pts.count, colour, alpha, width, additive)
    }

    private func lineOf(_ pts: [(Float, Float)], _ count: Int, _ colour: SIMD3<Float>, _ alpha: Float, _ width: Float, _ additive: Bool) {
        if count < 2 { return }
        if listCount(additive) + count * 6 > MilkFrame.mostVertices { return }
        let half = width * 0.5
        let rgba = SIMD4<Float>(colour.x, colour.y, colour.z, alpha * fade)
        var haveLast = false
        var wasLeft = SIMD2<Float>(0, 0)
        var wasRight = SIMD2<Float>(0, 0)
        let uv = SIMD2<Float>(0, 0)
        for index in 0..<count {
            let (x, y) = pts[index]
            let before = pts[max(index - 1, 0)]
            let after = pts[min(index + 1, count - 1)]
            var nx = -(after.1 - before.1)
            var ny = after.0 - before.0
            let length = max((nx * nx + ny * ny).squareRoot(), 1e-6)
            nx *= half / length
            ny *= half / length
            let left = clip(x + nx, y + ny)
            let right = clip(x - nx, y - ny)
            if haveLast {
                push(MilkVertex(pos: wasLeft, uv: uv, colour: rgba), additive)
                push(MilkVertex(pos: wasRight, uv: uv, colour: rgba), additive)
                push(MilkVertex(pos: left, uv: uv, colour: rgba), additive)
                push(MilkVertex(pos: left, uv: uv, colour: rgba), additive)
                push(MilkVertex(pos: wasRight, uv: uv, colour: rgba), additive)
                push(MilkVertex(pos: right, uv: uv, colour: rgba), additive)
            }
            haveLast = true
            wasLeft = left
            wasRight = right
        }
    }

    // A filled polygon, one colour in the middle and another at the edge.
    func disc(_ x: Float, _ y: Float, _ radius: Float, _ sides: Int, _ angle: Float, _ inner: SIMD3<Float>, _ innerAlpha: Float, _ outer: SIMD3<Float>, _ outerAlpha: Float, _ additive: Bool) {
        let n = min(max(sides, 3), 96)
        if listCount(additive) + n * 3 > MilkFrame.mostVertices { return }
        let centre = MilkVertex(pos: clip(x, y), uv: SIMD2<Float>(0, 0), colour: SIMD4<Float>(inner.x, inner.y, inner.z, innerAlpha * fade))
        let outerColour = SIMD4<Float>(outer.x, outer.y, outer.z, outerAlpha * fade)
        func corner(_ step: Int) -> MilkVertex {
            let t = Float(step) / Float(n) * Float.pi * 2 + angle
            let s = sinf(t), c = cosf(t)
            return MilkVertex(pos: clip(x + radius * c, y + radius * s), uv: SIMD2<Float>(0, 0), colour: outerColour)
        }
        for step in 0..<n {
            push(centre, additive)
            push(corner(step), additive)
            push(corner(step + 1), additive)
        }
    }

    // The cover picture, as a square centred on (x, y) with `half` as half its side (in picture units, so it
    // stays square), turned by `angle`. Its picture is the cover texture the renderer holds.
    func coverQuad(_ x: Float, _ y: Float, _ half: Float, _ angle: Float, _ alpha: Float) {
        if draw.cover.count + 6 > MilkFrame.mostVertices { return }
        let s = sinf(angle), c = cosf(angle)
        let rgba = SIMD4<Float>(1, 1, 1, max(0, alpha * fade))
        func corner(_ u: Float, _ v: Float) -> MilkVertex {
            // (u, v) from 0 to 1 over the cover, v going down; the corner offset is turned by `angle`.
            let ox = (u - 0.5) * 2 * half
            let oy = (0.5 - v) * 2 * half
            return MilkVertex(pos: clip(x + ox * c - oy * s, y + ox * s + oy * c), uv: SIMD2<Float>(u, v), colour: rgba)
        }
        let a = corner(0, 0), b = corner(1, 0), d = corner(0, 1), e = corner(1, 1)
        draw.cover.append(a); draw.cover.append(b); draw.cover.append(d)
        draw.cover.append(d); draw.cover.append(b); draw.cover.append(e)
    }

    // A soft glowing dot.
    func spot(_ x: Float, _ y: Float, _ radius: Float, _ colour: SIMD3<Float>, _ alpha: Float) {
        disc(x, y, radius, 12, 0, colour, alpha, colour, 0, true)
    }

    // An outline of a polygon.
    func ring(_ x: Float, _ y: Float, _ radius: Float, _ sides: Int, _ angle: Float, _ colour: SIMD3<Float>, _ alpha: Float, _ width: Float, _ additive: Bool) {
        let n = min(max(sides, 3), 128)
        for step in 0...n {
            let t = Float(step) / Float(n) * Float.pi * 2 + angle
            ringPoints[step] = (x + radius * cosf(t), y + radius * sinf(t))
        }
        lineOf(ringPoints, n + 1, colour, alpha, width, additive)
    }

    // A polygon filled with a piece of the last frame: `zoom` over 1 shows less of it, bigger, and `turn` turns it.
    func copy(_ x: Float, _ y: Float, _ radius: Float, _ sides: Int, _ angle: Float, _ zoom: Float, _ turn: Float, _ alpha: Float) {
        let n = min(max(sides, 3), 64)
        if draw.copied.count + n * 3 > MilkFrame.mostVertices { return }
        let zoomed = max(zoom, 0.05)
        let centre = MilkVertex(pos: clip(x, y), uv: SIMD2<Float>(0.5 + x / aspect * 0.5, 0.5 - y * 0.5), colour: SIMD4<Float>(1, 1, 1, alpha * fade))
        let edgeAlpha = max(0, alpha * fade)
        func corner(_ step: Int) -> MilkVertex {
            let t = Float(step) / Float(n) * Float.pi * 2
            let s = sinf(t + angle), c = cosf(t + angle)
            let ts = sinf(t + angle + turn), tc = cosf(t + angle + turn)
            let u = (x + radius * tc / zoomed) / aspect * 0.5 + 0.5
            let v = 0.5 - (y + radius * ts / zoomed) * 0.5
            return MilkVertex(pos: clip(x + radius * c, y + radius * s), uv: SIMD2<Float>(u, v), colour: SIMD4<Float>(1, 1, 1, edgeAlpha))
        }
        for step in 0..<n {
            draw.copied.append(centre)
            draw.copied.append(corner(step))
            draw.copied.append(corner(step + 1))
        }
    }

    // One of MilkDrop's simple waveforms.
    func wave(_ w: MilkWave) {
        let wl = MilkInput.waveLength
        let scale = w.scale * waveScale
        // Smoothed the way MilkDrop does it, running along the samples.
        let first = scale * (1 - w.smoothing)
        let keep = w.smoothing
        smoothLeft[0] = music.left[0] * scale
        smoothRight[0] = music.right[0] * scale
        for at in 1..<wl {
            smoothLeft[at] = music.left[at] * first + smoothLeft[at - 1] * keep
            smoothRight[at] = music.right[at] * first + smoothRight[at - 1] * keep
        }
        let t = music.time
        var mystery = w.param
        if (w.mode == 0 || w.mode == 1 || w.mode == 4) && !(w.param >= -1 && w.param <= 1) {
            mystery = abs(milkRem(w.param * 0.5 + 0.5, 1)) * 2 - 1
        }
        var alpha = w.alpha
        points.removeAll(keepingCapacity: true)
        second.removeAll(keepingCapacity: true)
        let pi = Float.pi
        switch w.mode {
        case 0:
            let count = wl / 2
            let offset = (wl - count) / 2
            for at in stride(from: 0, to: count, by: 2) {
                var rad: Float = 0.5 + 0.4 * smoothRight[at + offset] + mystery
                if at < count / 10 {
                    var mix = Float(at) / (Float(count) * 0.1)
                    mix = 0.5 - 0.5 * cosf(mix * pi)
                    let other: Float = 0.5 + 0.4 * smoothRight[min(at + count + offset, wl - 1)] + mystery
                    rad = other * (1 - mix) + rad * mix
                }
                let ang = Float(at) / Float(count - 1) * pi * 2 + t * 0.2
                points.append((rad * cosf(ang) + w.x, rad * sinf(ang) + w.y))
            }
            if let firstPoint = points.first { points.append(firstPoint) }
        case 1:
            alpha *= 1.25
            for at in stride(from: 0, to: wl / 2, by: 2) {
                let rad: Float = 0.53 + 0.43 * smoothRight[at] + mystery
                let ang: Float = smoothLeft[at + 32] * 1.57 + t * 2.3
                points.append((rad * cosf(ang) + w.x, rad * sinf(ang) + w.y))
            }
        case 2, 3:
            alpha *= w.mode == 2 ? 0.5 : 0.5 * music.treb * music.treb
            for at in stride(from: 0, to: wl - 32, by: 2) {
                points.append((smoothRight[at] + w.x, smoothLeft[at + 32] + w.y))
            }
        case 4:
            let mixer: Float = mystery * 0.5 + 0.5
            let w1: Float = 0.45 + 0.5 * mixer
            let w2: Float = 0.55 - 0.5 * mixer
            let count = wl - 25
            var p1: (Float, Float) = (0, 0)
            var p2: (Float, Float) = (0, 0)
            for at in 0..<count {
                let along: Float = -1 + 2 * Float(at) / Float(count)
                var x: Float = along * aspect + w.x + smoothRight[at + 25] * 0.44
                var y: Float = smoothLeft[at] * 0.47 + w.y
                if at > 1 {
                    x = x * w2 + w1 * (p1.0 * 2 - p2.0)
                    y = y * w2 + w1 * (p1.1 * 2 - p2.1)
                }
                p2 = p1
                p1 = (x, y)
                if at % 2 == 0 { points.append((x, y)) }
            }
        case 5:
            alpha *= 0.5
            let s = sinf(t * 0.3), c = cosf(t * 0.3)
            for at in stride(from: 0, to: wl - 32, by: 2) {
                let x0: Float = smoothRight[at] * smoothLeft[at + 32] + smoothLeft[at] * smoothRight[at + 32]
                let y0: Float = smoothRight[at] * smoothRight[at] - smoothLeft[at + 32] * smoothLeft[at + 32]
                points.append(((x0 * c - y0 * s) * 2 + w.x, (x0 * s + y0 * c) * 2 + w.y))
            }
        case 6, 7:
            let ang = pi / 2 * mystery
            let dy = sinf(ang), dx = cosf(ang)
            let py = sinf(ang + pi / 2), px = cosf(ang + pi / 2)
            let cx = px * w.x, cy = py * w.x
            let count = wl / 2
            let reach: Float = 3
            var sep: Float = 0
            if w.mode == 7 {
                let half = w.y * 0.5 + 0.5
                sep = max(half * half, 0)
            }
            for at in stride(from: 0, to: count, by: 2) {
                let along = (Float(at) / Float(count) * 2 - 1) * reach
                let bx = cx + dx * along, by = cy + dy * along
                let l: Float = 0.25 * smoothLeft[at] + sep
                points.append((bx + px * l, by + py * l))
                if w.mode == 7 {
                    let r: Float = 0.25 * smoothRight[at] - sep
                    second.append((bx + px * r, by + py * r))
                }
            }
        default:
            // The spectrum, bent along a line at the bottom.
            let count = 96
            for at in 0..<count {
                let along = Float(at) / Float(count - 1)
                let lvl = level(along) * scale
                points.append(((along * 2 - 1) * aspect + w.x, -0.92 + lvl * 0.8 + w.y))
            }
        }
        alpha = min(max(alpha, 0), 1)
        if alpha < 0.004 { return }
        let rgb = colour(w.hue)
        if w.dots {
            for at in stride(from: 0, to: points.count, by: 3) {
                disc(points[at].0, points[at].1, w.width * 1.2, 4, 0, rgb, alpha, rgb, alpha, w.additive)
            }
            return
        }
        line(points, rgb, alpha, w.width, w.additive)
        if !second.isEmpty {
            line(second, rgb, alpha, w.width, w.additive)
        }
    }
}

// MARK: the engine

// Everything about the picture that lives on the processor.
final class MilkEngine: MilkEngineAPI {
    static let uniformWords = 2 * MilkLook.wordsPerWarp + 5 * 4
    static let presets: [MilkPresetInfo] = MilkPresets.all.map { MilkPresetInfo(name: $0.name, tip: $0.tip) }

    // A preset body and what it last asked for.
    private struct Running {
        var body: MilkBody
        var look = MilkLook()
        init(_ body: @escaping MilkBody) { self.body = body }
    }

    private static let softPatterns: [MilkPattern] = [.circle, .plasma, .side, .diagonal, .checker, .stripes]

    private(set) var selected: Int
    var aspect: Float
    var transitionSeconds: Float = 2.5
    // Set by the screen while the cover texture exists; the cover looks fall back to the colour loop without it.
    var hasCover = false
    var draw: MilkDraw { frame.draw }
    private(set) var uniforms = [Float](repeating: 0, count: MilkEngine.uniformWords)

    // Read by the tests.
    private(set) var music = MilkMusic()
    private(set) var pattern: MilkPattern
    var hasSecond: Bool { b != nil }
    var isCutting: Bool { cut != nil }

    private var hearing = MilkHearing()
    private var a: Running
    private var b: Running?
    // A soft cut under way: how far along it is.
    private var cut: Float?
    private var warpClock: Float = 0
    private let frame = MilkFrame()
    private var size: (width: Int, height: Int)

    init(selected: Int, aspect: Float, size: (width: Int, height: Int)) {
        let all = MilkPresets.all
        let at = max(0, min(selected, all.count - 1))
        let preset = all[at]
        self.selected = at
        self.aspect = aspect
        self.size = size
        a = Running(preset.first)
        if let second = preset.second {
            b = Running(second.body)
            pattern = second.pattern
        } else {
            b = nil
            pattern = .whole
        }
    }

    func setSize(_ size: (width: Int, height: Int)) {
        self.size = size
    }

    // Moves on to another preset, by way of a soft cut.
    func select(_ index: Int) {
        let all = MilkPresets.all
        let at = max(0, min(index, all.count - 1))
        if at == selected { return }
        selected = at
        let slot = Int((music.frame &* 7) % UInt64(MilkEngine.softPatterns.count))
        b = a
        a = Running(all[at].first)
        cut = 0
        pattern = MilkEngine.softPatterns[slot]
    }

    private func padded(_ values: [Float], _ count: Int) -> [Float] {
        if values.count == count { return values }
        if values.count > count { return Array(values[0..<count]) }
        return values + [Float](repeating: 0, count: count - values.count)
    }

    // Works out one frame.
    func step(dt rawDt: Float, input: MilkInput, colours: [UInt8], feel: MilkFeel) {
        let all = MilkPresets.all
        let dt = min(max(rawDt.isNaN ? 1.0 / 30.0 : rawDt, 1.0 / 240.0), 0.1)
        let scaled = dt * max(feel.speed, 0.01)
        let heard = hearing.hear(input.energies, dt: dt)
        let now = heard.now, held = heard.held
        func reacted(_ value: Float) -> Float { max(1 + (value - 1) * feel.reactivity, 0) }
        music.time += scaled
        music.dt = dt
        music.frame += 1
        music.bass = reacted(now[0])
        music.mid = reacted(now[1])
        music.treb = reacted(now[2])
        music.bassAtt = reacted(held[0])
        music.midAtt = reacted(held[1])
        music.trebAtt = reacted(held[2])
        music.bands = padded(input.bands, 8)
        music.left = padded(input.left, MilkInput.waveLength)
        music.right = padded(input.right, MilkInput.waveLength)
        // A beat is a jump of the low end above what it has been doing.
        hearing.sinceBeat += dt
        music.beat = now[0] > 1.32 && now[0] > held[0] * 1.05 && hearing.sinceBeat > 0.16
        if music.beat {
            hearing.sinceBeat = 0
            music.kick = 1
        } else {
            music.kick *= powf(0.5, dt / 0.09)
        }
        warpClock += scaled * 0.6
        frame.draw.copied.removeAll(keepingCapacity: true)
        frame.draw.blended.removeAll(keepingCapacity: true)
        frame.draw.additive.removeAll(keepingCapacity: true)
        frame.draw.cover.removeAll(keepingCapacity: true)

        // During a soft cut the new preset comes in over the old. After one, a double preset's other half takes the old one's place.
        var amount: Float = 1
        if let current = cut {
            // As long as the listener has set a change of visualizer to take, or at once for a cut.
            let length = transitionSeconds
            let next: Float = length <= 0.01 ? 1 : current + dt / length
            cut = next
            amount = next
            if next >= 1 {
                cut = nil
                let preset = all[selected]
                if let second = preset.second {
                    b = Running(second.body)
                    pattern = second.pattern
                } else {
                    b = nil
                    pattern = .whole
                }
                amount = 1
            }
        } else if b != nil {
            // Two presets at once share the picture, the line between them slowly moving.
            amount = 0.5 + 0.12 * sinf(music.time * 0.17)
        }
        let eased = amount * amount * (3 - 2 * amount)
        var aWeight: Float = 1
        var bWeight: Float = 0
        if cut != nil {
            aWeight = eased
            bWeight = 1 - eased
        } else if b != nil {
            aWeight = 1
            bWeight = 1
        }

        frame.aspect = aspect
        frame.hasCover = hasCover
        frame.music = music
        frame.colours = colours
        frame.waveScale = feel.wave
        frame.punch = feel.punch
        runBody(&a, fade: aWeight)
        if b != nil {
            runBody(&b!, fade: bWeight)
        }

        let k = min(scaled * 30, 3)
        let words = MilkLook.wordsPerWarp
        let packedA = a.look.pack(k: k, warpClock: warpClock * a.look.warpSpeed, feel: feel)
        for i in 0..<words { uniforms[i] = packedA[i] }
        if let second = b {
            let packedB = second.look.pack(k: k, warpClock: warpClock * second.look.warpSpeed, feel: feel)
            for i in 0..<words { uniforms[words + i] = packedB[i] }
        }
        let aspectX: Float = 1
        let aspectY = Float(size.height) / Float(size.width)
        // Everything shown is the new preset's, once a cut has passed its middle, and a mix of the two before that.
        let hasB = b != nil
        let isCut = cut != nil
        func shown(_ x: Float, _ y: Float) -> Float {
            hasB ? y + (x - y) * (isCut ? eased : 0.5) : x
        }
        let la = a.look
        let lb = b?.look ?? la
        let echoAlpha = min(max(max(shown(la.echoAlpha, lb.echoAlpha), feel.echo), 0), 0.95)
        var echoZoom = lb.echoZoom
        if la.echoAlpha > 0 { echoZoom = la.echoZoom } else if feel.echo > 0 { echoZoom = 1.08 }
        var t = [Float](repeating: 0, count: 20)
        t[0] = amount
        t[1] = Float(pattern.rawValue)
        t[2] = music.time
        t[3] = hasB ? 1 : 0
        t[4] = 1 / Float(size.width)
        t[5] = 1 / Float(size.height)
        t[6] = aspectX
        t[7] = aspectY
        t[8] = shown(la.gamma, lb.gamma)
        t[9] = echoZoom
        t[10] = echoAlpha
        t[11] = Float(la.echoOrient)
        t[12] = la.brighten ? 1 : 0
        t[13] = la.darken ? 1 : 0
        t[14] = la.solarize ? 1 : 0
        t[15] = la.invert ? 1 : 0
        t[16] = shown(la.paletteMap, lb.paletteMap)
        t[17] = la.paletteFrom
        t[18] = shown(la.saturation, lb.saturation)
        t[19] = shown(la.vignette, lb.vignette)
        for i in 0..<20 { uniforms[words * 2 + i] = t[i] }
    }

    // Runs one preset body over a fresh look and keeps what it asked for.
    private func runBody(_ running: inout Running, fade: Float) {
        frame.look = MilkLook()
        frame.fade = fade
        running.body(frame)
        running.look = frame.look
    }
}
