import Foundation

// The presets: a port of the desktop's milk_presets.rs. Each one is a frame: how the picture should warp
// this time, and what gets drawn over it. All colours come from the cover's, and coordinates run from
// -aspect to +aspect across and -1 to 1 up, so a circle is round. Where the desktop used its fixed 16:9
// width, a preset reads the frame's `aspect`, so it fits any screen shape.

private let tau: Float = Float.pi * 2
private let pi: Float = Float.pi

private func one(_ name: String, _ tip: String, _ body: @escaping MilkBody) -> MilkPreset {
    MilkPreset(name: name, tip: tip, first: body, second: nil)
}

private func two(_ name: String, _ tip: String, _ first: @escaping MilkBody, _ second: @escaping MilkBody, _ pattern: MilkPattern) -> MilkPreset {
    MilkPreset(name: name, tip: tip, first: first, second: (body: second, pattern: pattern))
}

enum MilkPresets {
    // Every feedback visualizer, in the order they are listed. New ones go at the end, so a choice kept by its place still means the same one.
    static let all: [MilkPreset] = [
        one("Milk Bloom", "A ring of the sound itself, drifting outward and warping as it goes", milkBloom),
        one("Spiral Drain", "Everything turns and falls toward the middle, faster with the bass", spiralDrain),
        one("Milk Kaleidoscope", "A line of the sound folded six ways, spreading from the middle", kaleido),
        one("Mirror Hall", "Two lines of the sound, seen again flipped and zoomed", mirrorHall),
        one("Ink Drop", "Each beat drops a blot of colour that slowly curls away", inkDrop),
        one("Liquid Chrome", "A heavy warp over a solarized script of the sound", liquidChrome),
        one("Neon Tunnel", "Rings turn at the middle and rush out past you on the beat", neonTunnel),
        one("Milk Aurora", "Curtains of the spectrum rising and rippling", aurora),
        one("Feedback Galaxy", "Three arms of stars, wound into a galaxy by the warp", galaxy),
        one("Hex Forge", "Hexagons full of the last frame, folded and sharpened", hexForge),
        one("Smoke Rings", "Each beat blows a soft ring that spreads and blurs", smokeRings),
        one("Rain On Glass", "High sounds fall as drops that run slowly down", rainOnGlass),
        one("Solar Flare", "A sun in the middle, throwing out spikes with the bass", solarFlare),
        one("Oil Slick", "Faint loops of the sound, turning slowly through the cover's colours", oilSlick),
        one("Tesseract", "A four-dimensional cube turning, leaving its edges behind it", tesseract),
        one("Lissajous Loom", "Left against right, woven into long-lasting figures", lissajous),
        one("Complex Bloom", "The sound squared as a complex number, thrown outward", complexBloom),
        one("Ribbon Dance", "Two ribbons of the sound, turning around each other", ribbonDance),
        one("Spectrum Cathedral", "Bars of the spectrum rising in mirrored arches", cathedral),
        one("Radial Furnace", "The spectrum as rays, turning and fading", furnace),
        one("Plasma Feedback", "Soft lights warped into a plasma of the cover's colours", plasmaFeedback),
        one("Star Warp", "Stars born in the middle, flying past on every beat", starWarp),
        one("Petal Engine", "Petals folded five ways, opening with the music", petals),
        one("Bubble Chamber", "Rings released from the bottom, wobbling as they rise", bubbleChamber),
        one("Pulse Grid", "A grid bent by rings that spread out on the beat", pulseGrid),
        one("Jellyfish Bloom", "A bell that pulses with the bass, trailing tentacles", jellyfish),
        one("Double Helix", "Two strands twisting around each other, swelling with the spectrum", doubleHelix),
        one("Comet Swarm", "Fourteen comets, one for each part of the spectrum", cometSwarm),
        one("Fire Column", "The spectrum burning upward, in the cover's colours", fireColumn),
        one("Ocean Swell", "Rows of waves coming toward you, higher with the bass", oceanSwell),
        one("Crystal Shards", "Triangles full of the last frame, folded four ways", crystalShards),
        one("Moire Bloom", "Two gratings turning against each other", moireBloom),
        one("Ripple Tank", "Each beat drops a ring into rippling water", rippleTank),
        one("Orbitals", "Eight planets, one for each band, leaving their orbits behind them", orbitals),
        one("Event Horizon", "A dark middle swallowing a ring of light", eventHorizon),
        one("Time Tunnel", "The picture inside itself, again and again", timeTunnel),
        one("Glitch Scan", "A line of the sound torn sideways on every beat", glitchScan),
        one("Mirror Bloom", "A spiral of the sound, mirrored both ways", mirrorBloom),
        one("Silk Road", "Slow threads of colour, softening as they go", silkRoad),
        one("Vinyl Groove", "Grooves that light up with the band they carry", vinylGroove),
        one("Sonar Sweep", "A turning beam, with a blip for every beat", sonar),
        one("Lava Flow", "Warm blobs rising through a slow warp", lavaFlow),
        one("Prism Split", "Triangles split into echoes, with their colours drifting", prism),
        one("Dust Devil", "Motes spiralling up a wandering column", dustDevil),
        one("Tide Pool", "A ring of the sound in water that turns around a moving middle", tidePool),
        one("Fractal Bloom", "A branching tree that opens and closes with the middle of the music", fractalBloom),
        one("Constellation", "Stars that join up as the music reaches them", constellation),
        one("Strobe Lattice", "An eight-fold pattern tiled and flashing on the beat", strobeLattice),
        one("Heartbeat Line", "The sound drawn at one edge and carried slowly across", heartbeat),
        one("Vortex Sea", "A swirling sea with the spectrum riding along the bottom", vortexSea),
        one("Sine Garden", "Stems that grow with their part of the spectrum", sineGarden),
        one("Storm Cell", "Slow clouds, and a bolt of lightning on every beat", stormCell),
        one("Twelve Fold", "A script of the sound folded twelve ways", kaleidoWave),
        one("Liquid Ladder", "Rungs of colour stretched upward with the bass", liquidLadder),
        one("Pinwheel", "Blades of colour spun into a blur by the bass", pinwheel),
        two("Twin Spiral", "A drain inside a galaxy", spiralDrain, galaxy, .circle),
        two("Fire And Rain", "Flames up one side and rain down the other", fireColumn, rainOnGlass, .side),
        two("Mirror Tide", "A tide pool in a hall of mirrors, in plasma-shaped patches", mirrorHall, tidePool, .plasma),
        two("Neon Aurora", "A tunnel and an aurora, in stripes", neonTunnel, aurora, .stripes),
        two("Ink Galaxy", "Ink and stars, in plasma-shaped patches", inkDrop, galaxy, .plasma),
        two("Smoke Signal", "Smoke rings on one side and a heartbeat on the other", smokeRings, heartbeat, .side),
        two("Crystal Bloom", "Crystal inside a bloom", crystalShards, milkBloom, .circle),
        two("Chrome Rain", "Chrome and rain, split on the diagonal", liquidChrome, rainOnGlass, .diagonal),
        two("Solar Wind", "A sun with silk blowing past it", solarFlare, silkRoad, .circle),
        two("Deep Sonar", "A sonar over the waves, in stripes", sonar, oceanSwell, .stripes),
        two("Lava Bubbles", "Lava and bubbles, in a checkerboard", lavaFlow, bubbleChamber, .checker),
        two("Helix Storm", "A helix and a swarm of comets, on the diagonal", doubleHelix, cometSwarm, .diagonal),
        one("Gufy Halo", "Gufy's own: a halo of the spectrum round the middle, with a ring on every kick", gufyHalo),
        one("Gufy Glass", "Gufy's own: soft lights in the cover's colours drifting like liquid glass", gufyGlass),
        one("Gufy Bounce", "Gufy's own: a ball bouncing on each band of the spectrum, rising away as trails", gufyBounce),
        one("Cover Pulse", "Gufy's own: the cover itself, swelling with the bass and smearing into trails", coverPulse),
        one("Cover Kaleido", "Gufy's own: the cover folded through a slowly turning kaleidoscope", coverKaleido),
    ]

    // MARK: looks made from the cover picture (no cover: the colour loop's own looks)

    static func coverPulse(_ f: MilkFrame) {
        guard f.hasCover else { milkBloom(f); return }
        let m = f.music
        f.look.zoom = 1.012
        f.look.rot = 0.004 * sinf(m.time * 0.25)
        f.look.warp = 0.5
        f.look.decay = 0.93
        // Square, as wide as the screen is across (or as tall, on a wide screen), swelling with the bass.
        let swell = 0.8 + 0.12 * min(max(m.bassAtt, 0), 2) + 0.1 * f.kick()
        f.coverQuad(0, 0, min(f.aspect, 1) * swell, 0, 0.9)
    }

    static func coverKaleido(_ f: MilkFrame) {
        guard f.hasCover else { kaleido(f); return }
        let m = f.music
        f.look.fold = 6
        f.look.foldRot = m.time * 0.08
        f.look.zoom = 1.015 + 0.012 * f.kick()
        f.look.warp = 0.3
        f.look.decay = 0.95
        f.coverQuad(0.12 * sinf(m.time * 0.4), 0.1 * cosf(m.time * 0.3), min(f.aspect, 1) * 0.55, m.time * 0.15, 0.5)
    }

    // MARK: the presets, in the desktop's order

    static func milkBloom(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.012 + 0.012 * m.bassAtt
        f.look.rot = 0.003 * sinf(m.time * 0.3)
        f.look.warp = 0.7
        f.look.decay = 0.975
        f.wave(MilkWave(mode: 0, hue: m.time * 0.05, alpha: 0.55, param: -0.1 + 0.12 * f.kick(), width: 0.012))
    }

    static func spiralDrain(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 0.985 - 0.012 * (m.bassAtt - 1)
        f.look.rot = 0.035 + 0.02 * m.midAtt
        f.look.rotRad = SIMD3<Float>(0.03, 6, m.time * 0.4)
        f.look.decay = 0.985
        f.wave(MilkWave(mode: 1, hue: m.time * 0.07, alpha: 0.75, param: 0.25, width: 0.014))
        f.wave(MilkWave(mode: 0, hue: m.time * 0.07 + 0.3, alpha: 0.6, param: 0.35, width: 0.012))
    }

    static func kaleido(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 6
        f.look.foldRot = m.time * 0.08
        f.look.rot = 0.012 * sinf(m.time * 0.21)
        f.look.zoom = 1.018 + 0.015 * f.kick()
        f.look.warp = 0.35
        f.look.decay = 0.96
        let param: Float = -0.17 + 0.12 * sinf(m.time * 0.33)
        let x: Float = 0.06 * sinf(m.time * 0.5)
        f.wave(MilkWave(mode: 6, hue: m.time * 0.09, alpha: 0.9, param: param, x: x, width: 0.016))
    }

    static func mirrorHall(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.01
        f.look.echoAlpha = 0.5
        f.look.echoZoom = 1.04 + 0.03 * sinf(m.time * 0.2)
        f.look.echoOrient = 1 + UInt32(milkWhole(m.time * 0.05) % 3)
        f.look.decay = 0.965
        f.wave(MilkWave(mode: 7, hue: m.time * 0.06, alpha: 0.8, param: 0.2 * sinf(m.time * 0.4), y: -0.1, width: 0.012))
    }

    static func inkDrop(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.002
        f.look.warp = 1.6
        f.look.warpScale = 0.6
        f.look.decay = 0.992
        f.look.blur = 0.25
        if m.beat {
            let x = (f.random() - 0.5) * 2.8
            let y = (f.random() - 0.5) * 1.6
            let hue = f.random()
            let colour = f.colour(hue)
            let size = 0.12 + 0.2 * f.random()
            f.disc(x, y, size, 24, 0, colour, 0.9, colour, 0, false)
        }
        let colour = f.colour(m.time * 0.03)
        let sx: Float = 0.9 * sinf(m.time * 0.31)
        let sy: Float = 0.6 * cosf(m.time * 0.43)
        f.spot(sx, sy, 0.05 + 0.05 * m.trebAtt, colour, 0.25)
    }

    static func liquidChrome(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.005 + 0.012 * m.midAtt
        f.look.warp = 2.2
        f.look.solarize = true
        f.look.paletteMap = 0.45
        f.look.paletteFrom = m.time * 0.02
        f.look.decay = 0.96
        f.wave(MilkWave(mode: 4, hue: m.time * 0.04, alpha: 0.9, param: 0.2, width: 0.018))
    }

    static func neonTunnel(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.035 + 0.025 * f.kick()
        f.look.zoomExp = 1.25
        f.look.rot = 0.012 * sinf(m.time * 0.25)
        f.look.decay = 0.94
        let radius: Float = 0.1 + 0.12 * min(m.bassAtt, 2)
        let colour = f.colour(m.time * 0.12)
        f.ring(0, 0, radius, 6, m.time * 0.6, colour, 0.65, 0.02, true)
        let second = f.colour(m.time * 0.12 + 0.33)
        f.ring(0, 0, radius * 0.6, 3, -m.time * 0.9, second, 0.55, 0.012, true)
    }

    static func aurora(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dy = -0.004
        f.look.driftX = SIMD3<Float>(0.006, 10, m.time * 0.9)
        f.look.decay = 0.975
        f.look.blur = 0.1
        var points = [(Float, Float)](repeating: (0, 0), count: 64)
        for line in 0..<3 {
            let h = Float(line) * 0.3
            for at in 0..<64 {
                let x = (Float(at) / 63 * 2 - 1) * asp
                let level = f.level(Float(at) / 63)
                let wave: Float = sinf(x * 2 + m.time * (0.7 + h))
                points[at] = (x, -0.75 + 0.2 * Float(line) + 0.25 * level * wave)
            }
            let colour = f.colour(h + m.time * 0.05)
            f.line(points, colour, 0.55, 0.02, true)
        }
    }

    static func galaxy(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 0.992
        f.look.rotRad = SIMD3<Float>(0.05, 3.5, m.time * 0.3)
        f.look.rot = 0.012
        f.look.decay = 0.985
        for arm in 0..<3 {
            for star in 0..<6 {
                let r: Float = 0.1 + 0.14 * Float(star) + 0.05 * m.bassAtt
                let a: Float = Float(arm) * tau / 3 + m.time * 0.5 + r * 2.2
                let colour = f.colour(Float(arm) * 0.25 + Float(star) * 0.05 + m.time * 0.03)
                f.spot(r * cosf(a), r * sinf(a), 0.018 + 0.012 * m.treb, colour, 0.8)
            }
        }
    }

    static func hexForge(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 3
        f.look.foldRot = m.time * 0.1
        f.look.rot = 0.02
        f.look.decay = 0.97
        f.look.sharpen = 0.08
        f.copy(0, 0, 0.55 + 0.1 * min(m.bassAtt, 1.5), 6, m.time * 0.3, 1.25, 0.15, 0.7)
        let colour = f.colour(m.time * 0.1)
        f.ring(0, 0, 0.3 + 0.2 * f.kick(), 6, m.time * 0.3, colour, 0.9, 0.018, true)
    }

    static func smokeRings(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.022
        f.look.warp = 0.45
        f.look.decay = 0.975
        f.look.blur = 0.12
        if m.beat {
            let colour = f.colour(m.time * 0.1)
            f.ring(0, 0, 0.2, 48, 0, colour, 1, 0.07, true)
        }
        let colour = f.colour(m.time * 0.1 + 0.5)
        f.spot(0, 0, 0.1 + 0.1 * min(m.bassAtt, 1.5), colour, 0.25)
    }

    static func rainOnGlass(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dy = 0.006
        f.look.driftX = SIMD3<Float>(0.0015, 40, m.time * 0.3)
        f.look.decay = 0.992
        f.look.blur = 0.03
        let drops = milkWhole(2 + m.treb * 4)
        for _ in 0..<min(drops, 12) {
            let x = (f.random() - 0.5) * 2 * asp
            let y = f.random() * 1.2 - 0.2
            let hue = f.random() * 0.5 + m.time * 0.03
            let colour = f.colour(hue)
            let size: Float = 0.018 + 0.03 * f.random()
            let long: Float = 0.06 + 0.2 * f.random()
            f.line([(x, y + long), (x, y)], colour, 0.55, size * 0.35, true)
            f.spot(x, y, size, colour, 1)
        }
    }

    static func solarFlare(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.03 + 0.01 * m.bassAtt
        f.look.zoomAng = SIMD3<Float>(0.025, 12, m.time * 0.5)
        f.look.decay = 0.9
        let inner = f.colour(m.time * 0.02)
        let outer = f.colour(m.time * 0.02 + 0.25)
        f.disc(0, 0, 0.16 + 0.1 * min(m.bassAtt, 2), 32, 0, inner, 0.7, outer, 0.05, true)
    }

    static func oilSlick(_ f: MilkFrame) {
        let m = f.music
        f.look.warp = 3
        f.look.warpSpeed = 0.5
        f.look.decay = 0.995
        f.look.paletteMap = 0.75
        f.look.paletteFrom = m.time * 0.03
        f.wave(MilkWave(mode: 2, hue: m.time * 0.05, alpha: 0.45, scale: 1.2, width: 0.006))
    }

    static func tesseract(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.006
        f.look.decay = 0.93
        let a = m.time * 0.4, b = m.time * 0.27, c = m.time * 0.19
        let size: Float = 0.42 + 0.14 * f.kick()
        let ca = cosf(a), sa = sinf(a), cb = cosf(b), sb = sinf(b), cc = cosf(c), sc = sinf(c)
        func project(_ corner: Int) -> (Float, Float) {
            func bit(_ n: Int) -> Float { corner & (1 << n) != 0 ? 1 : -1 }
            var x = bit(0), y = bit(1), z = bit(2), w = bit(3)
            let x1 = x * ca - w * sa
            let w1 = x * sa + w * ca
            x = x1; w = w1
            let y1 = y * cb - z * sb
            let z1 = y * sb + z * cb
            y = y1; z = z1
            let x2 = x * cc - z * sc
            let z2 = x * sc + z * cc
            x = x2; z = z2
            let near: Float = 1 / (3 - w) * 2
            let far: Float = 1 / (3.2 - z) * 2
            let depth = near * far
            return (x * depth * size, y * depth * size)
        }
        var edge: [(Float, Float)] = [(0, 0), (0, 0)]
        for corner in 0..<16 {
            for bit in 0..<4 where corner & (1 << bit) == 0 {
                edge[0] = project(corner)
                edge[1] = project(corner | (1 << bit))
                let colour = f.colour(Float(bit) * 0.25 + m.time * 0.05)
                f.line(edge, colour, 0.85, 0.012, true)
            }
        }
    }

    static func lissajous(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.985
        f.look.rot = 0.003
        f.wave(MilkWave(mode: 3, hue: m.time * 0.07, alpha: 1, scale: 1.3, smoothing: 0.5, width: 0.005))
    }

    static func complexBloom(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.015
        f.look.rot = 0.005
        f.look.decay = 0.96
        f.wave(MilkWave(mode: 5, hue: m.time * 0.08, alpha: 0.9, scale: 1.8, smoothing: 0.4, width: 0.008))
    }

    static func ribbonDance(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.95
        f.look.driftY = SIMD3<Float>(0.003, 7, m.time)
        f.look.zoom = 1.003
        f.wave(MilkWave(mode: 7, hue: m.time * 0.1, alpha: 0.85, scale: 1.3, param: sinf(m.time * 0.4), y: 0.15, width: 0.02))
    }

    static func cathedral(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.mirrorX = true
        f.look.dy = -0.003
        f.look.zoom = 1.008
        f.look.echoAlpha = 0.3
        f.look.echoZoom = 1.1
        f.look.decay = 0.92
        let bars = 28
        for bar in 0..<bars {
            let along = Float(bar) / Float(bars - 1)
            let level = f.level(along)
            let x = (along * 2 - 1) * asp * 0.96
            let colour = f.colour(along * 0.6 + m.time * 0.03)
            f.line([(x, -1), (x, -1 + 1.5 * level * level)], colour, 0.4, 0.04, true)
        }
    }

    static func furnace(_ f: MilkFrame) {
        let m = f.music
        f.look.rot = 0.02
        f.look.decay = 0.93
        let rays = 48
        for ray in 0..<rays {
            let along = Float(ray) / Float(rays)
            let level = f.level(abs(along * 2 - 1))
            let a = along * tau + m.time * 0.2
            let s = sinf(a), c = cosf(a)
            let from: Float = 0.22
            let to: Float = 0.22 + 0.75 * level
            let colour = f.colour(along + m.time * 0.05)
            f.line([(c * from, s * from), (c * to, s * to)], colour, 0.5, 0.018, true)
        }
    }

    static func plasmaFeedback(_ f: MilkFrame) {
        let m = f.music
        f.look.warp = 1.2
        f.look.decay = 0.98
        f.look.blur = 0.2
        f.look.paletteMap = 0.6
        f.look.paletteFrom = m.time * 0.02
        for at in 0..<5 {
            let i = Float(at)
            let x: Float = 1.3 * sinf(m.time * (0.17 + 0.05 * i) + i * 2)
            let y: Float = 0.8 * cosf(m.time * (0.23 + 0.04 * i) + i)
            let colour = f.colour(i * 0.2 + m.time * 0.02)
            f.spot(x, y, 0.22 + 0.14 * f.level(i / 5), colour, 0.32)
        }
    }

    static func starWarp(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.045 + 0.05 * f.kick()
        f.look.rot = 0.004
        f.look.decay = 0.955
        let stars = milkWhole(10 + 12 * min(m.treb, 2))
        for _ in 0..<stars {
            let a = f.random() * tau
            let r = 0.06 + f.random() * 0.8
            let hue = f.random() * 0.6 + m.time * 0.02
            let colour = f.colour(hue)
            let s = sinf(a), c = cosf(a)
            let far = r + 0.03 + 0.07 * r
            f.line([(c * r, s * r), (c * far, s * far)], colour, 1, 0.007 + 0.012 * r, true)
        }
    }

    static func petals(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 5
        f.look.foldRot = -m.time * 0.05
        f.look.zoom = 1.01
        f.look.echoAlpha = 0.3
        f.look.echoZoom = 1.06
        f.look.echoOrient = 3
        f.look.decay = 0.97
        for petal in 0..<3 {
            let i = Float(petal)
            let r: Float = 0.26 + 0.22 * i + 0.14 * f.level(i / 3)
            let a: Float = -0.32 + 0.2 * sinf(m.time * (0.4 - 0.1 * i) + i * 1.3)
            let inner = f.colour(i * 0.2 + m.time * 0.04)
            let outer = f.colour(i * 0.2 + m.time * 0.04 + 0.2)
            f.disc(r * cosf(a), r * sinf(a), 0.1 + 0.07 * f.kick(), 5, a, inner, 0.3, outer, 0, true)
        }
    }

    static func bubbleChamber(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dy = -0.004
        f.look.driftX = SIMD3<Float>(0.003, 18, m.time * 0.8)
        f.look.decay = 0.992
        if m.beat || f.random() < 0.3 * max(m.treb, 0.5) {
            let x = (f.random() - 0.5) * 2 * asp
            let y = f.random() * 0.6 - 1
            let r: Float = 0.04 + 0.13 * f.random()
            let hue = f.random()
            let colour = f.colour(hue)
            f.disc(x, y, r, 24, 0, colour, 0.06, colour, 0.4, true)
            f.ring(x, y, r, 24, 0, colour, 1, 0.016, true)
        }
    }

    static func pulseGrid(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.zoomRad = SIMD3<Float>(0.03 + 0.03 * f.kick(), 12, -m.time * 4)
        f.look.decay = 0.9
        let colour = f.colour(m.time * 0.05)
        let glow: Float = 0.25 + 0.25 * min(m.midAtt, 2)
        for line in -8...8 {
            let x = Float(line) * 0.21
            f.line([(x, -1), (x, 1)], colour, glow, 0.006, true)
        }
        let other = f.colour(m.time * 0.05 + 0.4)
        for line in -5...5 {
            let y = Float(line) * 0.2
            f.line([(-asp, y), (asp, y)], other, glow, 0.006, true)
        }
    }

    static func jellyfish(_ f: MilkFrame) {
        let m = f.music
        f.look.dy = -0.002
        f.look.decay = 0.96
        f.look.blur = 0.08
        let x: Float = 0.5 * sinf(m.time * 0.21)
        let y: Float = 0.25 + 0.2 * sinf(m.time * 0.31)
        let pulse: Float = 0.2 + 0.12 * min(m.bassAtt, 2)
        let bell = f.colour(m.time * 0.03)
        let rim = f.colour(m.time * 0.03 + 0.2)
        f.disc(x, y, pulse, 28, 0, bell, 0.35, rim, 0, true)
        var strand = [(Float, Float)](repeating: (0, 0), count: 24)
        for arm in 0..<7 {
            let i = Float(arm) / 6 - 0.5
            for at in 0..<24 {
                let t = Float(at) / 23
                let sway: Float = 0.08 * t * sinf(t * 7 + m.time * 2 + i * 5)
                strand[at] = (x + i * pulse * 1.8 + sway, y - pulse * 0.4 - t * 0.9)
            }
            f.line(strand, rim, 0.45, 0.006, true)
        }
    }

    static func doubleHelix(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dx = 0.002
        f.look.decay = 0.93
        var top = [(Float, Float)](repeating: (0, 0), count: 48)
        var bottom = [(Float, Float)](repeating: (0, 0), count: 48)
        let twist = m.time * 1.2
        for at in 0..<48 {
            let x = (Float(at) / 47 * 2 - 1) * asp
            let a = x * 2.4 + twist
            let high: Float = 0.4 + 0.2 * f.level(Float(at) / 47)
            top[at] = (x, high * sinf(a))
            bottom[at] = (x, -high * sinf(a))
        }
        let one = f.colour(m.time * 0.05)
        let two = f.colour(m.time * 0.05 + 0.5)
        f.line(top, one, 0.95, 0.016, true)
        f.line(bottom, two, 0.95, 0.016, true)
        for rung in stride(from: 0, to: 48, by: 4) {
            f.line([top[rung], bottom[rung]], one, 0.3, 0.005, true)
        }
    }

    static func cometSwarm(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.975
        f.look.rot = 0.002
        for comet in 0..<14 {
            let i = Float(comet)
            let t: Float = m.time * (0.25 + 0.02 * i) + i * 0.7
            let x: Float = 1.5 * sinf(t * 1.3) * cosf(t * 0.31)
            let y: Float = 0.85 * sinf(t * 0.9 + i)
            let colour = f.colour(i / 14 + m.time * 0.02)
            f.spot(x, y, 0.03 + 0.04 * f.level(i / 14), colour, 0.95)
        }
    }

    static func fireColumn(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dy = -0.012
        f.look.driftX = SIMD3<Float>(0.012, 22, m.time * 2.5)
        f.look.warp = 0.7
        f.look.decay = 0.93
        f.look.blur = 0.12
        f.look.paletteMap = 0.8
        f.look.paletteFrom = 0.05
        var points = [(Float, Float)](repeating: (0, 0), count: 80)
        for at in 0..<80 {
            let along = Float(at) / 79
            points[at] = ((along * 2 - 1) * asp, -0.95 + 0.4 * f.level(abs(along * 2 - 1)))
        }
        let colour = f.colour(0.5)
        f.line(points, colour, 1, 0.06, true)
    }

    static func oceanSwell(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.decay = 0.88
        var points = [(Float, Float)](repeating: (0, 0), count: 64)
        for row in 0..<9 {
            let depth = Float(row) / 8
            let y0: Float = -0.95 + depth * depth * 1.5
            let amp: Float = 0.14 * (1 - depth * 0.7) * (0.5 + min(m.bassAtt, 2) * 0.5)
            for at in 0..<64 {
                let x = (Float(at) / 63 * 2 - 1) * asp
                let phase: Float = x * (2 + depth * 4) + m.time * (1.4 - depth * 0.6) + Float(row)
                points[at] = (x, y0 + amp * sinf(phase))
            }
            let colour = f.colour(depth * 0.4 + m.time * 0.02)
            f.line(points, colour, 0.75 - 0.4 * depth, 0.012, true)
        }
    }

    static func crystalShards(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 4
        f.look.foldRot = m.time * 0.04
        f.look.sharpen = 0.2
        f.look.decay = 0.97
        for shard in 0..<3 {
            let i = Float(shard)
            let a: Float = -0.39 + 0.28 * sinf(m.time * (0.3 + 0.1 * i) + i * 2.1)
            let r: Float = 0.2 + 0.26 * i + 0.1 * f.level(i / 3)
            let x = r * cosf(a), y = r * sinf(a)
            f.copy(x, y, 0.2, 3, a * 2 + m.time * 0.2, 1.3, 0.5, 0.45)
            let colour = f.colour(i * 0.2 + m.time * 0.05)
            let ringR: Float = 0.07 + 0.09 * f.kick() + 0.06 * f.level(i / 3)
            f.ring(x, y, ringR, 3, m.time * (0.5 + 0.2 * i) + i, colour, 0.9, 0.012, true)
        }
        if m.beat {
            let colour = f.colour(m.time * 0.1)
            f.disc(0, 0, 0.22, 3, m.time, colour, 1, colour, 0.3, true)
        }
    }

    static func moireBloom(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.6
        let colour = f.colour(m.time * 0.05)
        let other = f.colour(m.time * 0.05 + 0.5)
        let gratings: [(Float, SIMD3<Float>, Float)] = [(m.time * 0.09, colour, 1), (-m.time * 0.07 + 0.3, other, 1.08)]
        for (turn, tint, rate) in gratings {
            let s = sinf(turn), c = cosf(turn)
            for line in -18...18 {
                let at = Float(line) * 0.1 * rate
                let p0: (Float, Float) = (c * at - s * 2.2, s * at + c * 2.2)
                let p1: (Float, Float) = (c * at + s * 2.2, s * at - c * 2.2)
                f.line([p0, p1], tint, 0.2 + 0.25 * min(m.midAtt, 2), 0.012, true)
            }
        }
    }

    static func rippleTank(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.012
        f.look.zoomRad = SIMD3<Float>(0.02, 30, -m.time * 6)
        f.look.decay = 0.975
        if m.beat || f.random() < 0.08 * m.treb {
            let x = (f.random() - 0.5) * 2.4
            let y = (f.random() - 0.5) * 1.4
            let hue = f.random()
            let colour = f.colour(hue)
            f.ring(x, y, 0.16, 36, 0, colour, 1, 0.03, true)
        }
        let colour = f.colour(m.time * 0.03)
        f.spot(0, 0, 0.05 + 0.1 * f.kick(), colour, 0.5)
    }

    static func orbitals(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.985
        for planet in 0..<8 {
            let i = Float(planet)
            let r: Float = 0.14 + 0.1 * i
            let a: Float = m.time * (1.3 - 0.13 * i) + i * 2.1
            let level = m.bands[planet]
            let colour = f.colour(i / 8)
            f.spot(r * cosf(a) * 1.5, r * sinf(a), 0.018 + 0.05 * level, colour, 0.95)
        }
    }

    static func eventHorizon(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 0.96
        f.look.rotRad = SIMD3<Float>(0.09, 2.5, m.time * 0.2)
        f.look.rot = 0.03
        f.look.decay = 0.99
        let reach: Float = 0.36 + 0.1 * min(m.bassAtt, 2)
        for at in 0..<24 {
            let a: Float = Float(at) / 24 * tau + m.time * 0.8
            let colour = f.colour(Float(at) / 24 + m.time * 0.03)
            f.spot(reach * cosf(a), reach * sinf(a), 0.02 + 0.02 * min(m.treb, 2), colour, 0.8)
        }
        // The dark middle eats whatever falls into it.
        f.disc(0, 0, 0.17, 32, 0, .zero, 1, .zero, 0.85, false)
    }

    static func timeTunnel(_ f: MilkFrame) {
        let m = f.music
        f.look.rot = 0.006
        f.look.decay = 0.96
        f.copy(0, 0, 0.8, 8, m.time * 0.2, 0.84, 0.08 + 0.05 * sinf(m.time * 0.3), 0.88)
        let colour = f.colour(m.time * 0.08)
        f.ring(0, 0, 0.9 + 0.1 * f.kick(), 8, m.time * 0.2, colour, 0.9, 0.018, true)
    }

    static func glitchScan(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.9
        f.look.driftX = SIMD3<Float>(0.004 + 0.05 * f.kick(), 90, m.time * 3)
        f.look.invert = m.kick > 0.85
        let colour = f.colour(m.time * 0.1)
        f.wave(MilkWave(mode: 6, hue: m.time * 0.1, alpha: 0.95, scale: 1.5, param: 0, width: 0.02))
        let streaks = milkWhole(1 + 4 * min(m.treb, 2))
        for _ in 0..<streaks {
            let y = f.random() * 2 - 1
            let x = (f.random() - 0.5) * 3.2
            let long: Float = 0.1 + f.random() * 0.8
            f.line([(x, y), (x + long, y)], colour, 0.7, 0.008, true)
        }
    }

    static func mirrorBloom(_ f: MilkFrame) {
        let m = f.music
        f.look.mirrorX = true
        f.look.mirrorY = true
        f.look.warp = 1
        f.look.zoom = 1.012
        f.look.decay = 0.975
        f.wave(MilkWave(mode: 1, hue: m.time * 0.06, alpha: 0.8, param: -0.15, x: -0.65, y: 0.4, width: 0.012))
    }

    static func silkRoad(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.warp = 0.4
        f.look.blur = 0.3
        f.look.decay = 0.97
        var points = [(Float, Float)](repeating: (0, 0), count: 72)
        for strand in 0..<6 {
            let i = Float(strand)
            for at in 0..<72 {
                let x = (Float(at) / 71 * 2 - 1) * asp
                let phase: Float = x * (0.7 + 0.1 * i) + m.time * (0.3 + 0.05 * i) + i * 1.1
                let swell: Float = 0.5 + 0.5 * f.level(i / 6)
                points[at] = (x, 0.65 * sinf(phase) * swell)
            }
            let colour = f.colour(i / 6 + m.time * 0.02)
            f.line(points, colour, 0.3, 0.02, true)
        }
    }

    static func vinylGroove(_ f: MilkFrame) {
        let m = f.music
        f.look.rot = 0.05
        f.look.decay = 0.8
        for groove in 0..<11 {
            let i = Float(groove)
            let r: Float = 0.12 + 0.08 * i
            let level = f.level(i / 10)
            let colour = f.colour(i / 11 + m.time * 0.02)
            f.ring(0, 0, r + 0.03 * level, 64, m.time, colour, 0.3 + 0.65 * level, 0.008, true)
        }
    }

    static func sonar(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.975
        let a = m.time * 1.4
        let colour = f.colour(m.time * 0.03)
        let reach: Float = 1.15
        f.line([(0, 0), (reach * cosf(a), reach * sinf(a))], colour, 1, 0.025, true)
        if m.beat {
            let r: Float = 0.2 + f.random() * 0.85
            let at: Float = a - f.random() * 0.2
            let hue = f.random()
            let blip = f.colour(hue)
            f.spot(r * cosf(at), r * sinf(at), 0.06, blip, 1)
        }
        for ring in 1..<4 {
            f.ring(0, 0, Float(ring) * 0.32, 48, 0, colour, 0.06, 0.004, true)
        }
    }

    static func lavaFlow(_ f: MilkFrame) {
        let m = f.music
        f.look.warp = 2.6
        f.look.warpSpeed = 0.35
        f.look.warpScale = 0.7
        f.look.dy = -0.002
        f.look.decay = 0.992
        f.look.paletteMap = 0.9
        f.look.paletteFrom = 0.1
        for blob in 0..<4 {
            let i = Float(blob)
            let x: Float = 1.3 * sinf(m.time * 0.13 + i * 1.6)
            let colour = f.colour(0.3 + i * 0.1)
            f.spot(x, -0.8, 0.22 + 0.2 * f.level(i / 4), colour, 0.4)
        }
    }

    static func prism(_ f: MilkFrame) {
        let m = f.music
        f.look.echoAlpha = 0.5
        f.look.echoZoom = 1.2
        f.look.echoOrient = 3
        f.look.decay = 0.96
        let colour = f.colour(m.time * 0.08)
        f.ring(0, 0, 0.42 + 0.16 * min(m.bassAtt, 2), 3, m.time * 0.4, colour, 0.95, 0.018, true)
        let other = f.colour(m.time * 0.08 + 0.33)
        f.ring(0, 0, 0.25, 3, -m.time * 0.6, other, 0.75, 0.012, true)
    }

    static func dustDevil(_ f: MilkFrame) {
        let m = f.music
        f.look.dy = -0.005
        f.look.rot = 0.015
        f.look.decay = 0.96
        for mote in 0..<18 {
            let i = Float(mote) / 18
            let y: Float = milkRem(i * 2 + m.time * 0.3, 2) - 1
            let r: Float = 0.1 + (y + 1) * 0.32
            let a: Float = m.time * 3 + i * 12
            let colour = f.colour(i + m.time * 0.02)
            let x: Float = 0.25 * sinf(m.time * 0.4) + r * cosf(a)
            f.spot(x, y, 0.012 + 0.02 * min(m.treb, 2), colour, 0.9)
        }
    }

    static func tidePool(_ f: MilkFrame) {
        let m = f.music
        f.look.cx = 0.5 + 0.2 * sinf(m.time * 0.13)
        f.look.cy = 0.5 + 0.2 * cosf(m.time * 0.17)
        f.look.rot = 0.012
        f.look.zoom = 1.003
        f.look.decay = 0.985
        let param: Float = -0.28 + 0.1 * min(m.bassAtt, 2)
        let x: Float = 0.5 * sinf(m.time * 0.19)
        let y: Float = 0.3 * cosf(m.time * 0.23)
        f.wave(MilkWave(mode: 0, hue: m.time * 0.04, alpha: 0.7, param: param, x: x, y: y, width: 0.008))
    }

    // One branch and the two that grow from its end, as deep as it is asked to go.
    static func branch(_ f: MilkFrame, _ x: Float, _ y: Float, _ angle: Float, _ length: Float, _ depth: Int, _ spread: Float) {
        let tx = x + length * cosf(angle)
        let ty = y + length * sinf(angle)
        let colour = f.colour(Float(depth) * 0.12 + f.music.time * 0.03)
        f.line([(x, y), (tx, ty)], colour, 0.55 + 0.08 * Float(depth), 0.003 + 0.0025 * Float(depth), true)
        if depth > 0 {
            branch(f, tx, ty, angle + spread, length * 0.72, depth - 1, spread)
            branch(f, tx, ty, angle - spread, length * 0.72, depth - 1, spread)
        }
    }

    static func fractalBloom(_ f: MilkFrame) {
        let m = f.music
        f.look.decay = 0.9
        f.look.rot = 0.004
        let spread: Float = 0.45 + 0.35 * min(m.midAtt, 2) * 0.5 + 0.1 * sinf(m.time * 0.4)
        for arm in 0..<3 {
            branch(f, 0, 0, Float(arm) * tau / 3 + m.time * 0.1, 0.26 + 0.08 * f.kick(), 5, spread)
        }
    }

    static func constellation(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.decay = 0.92
        var stars = [(Float, Float)](repeating: (0, 0), count: 26)
        for index in 0..<26 {
            let i = Float(index)
            // Places that wander slowly, and stay the same from one frame to the next.
            let px: Float = sinf(i * 12.9898) * 43758.547
            let py: Float = sinf(i * 78.233) * 12543.123
            let sx: Float = milkFract(px) * asp + 0.05 * sinf(m.time * 0.3 + i)
            let sy: Float = milkFract(py) + 0.05 * cosf(m.time * 0.23 + i * 2)
            stars[index] = (sx, sy)
        }
        for index in 0..<stars.count {
            let (x, y) = stars[index]
            let colour = f.colour(Float(index) / 26 + m.time * 0.02)
            f.spot(x, y, 0.016 + 0.02 * min(m.treb, 2), colour, 0.95)
            let next = stars[(index + 3 + milkWhole(m.time * 0.2)) % stars.count]
            let glow: Float = 0.08 + 0.3 * f.level(Float(index) / 26)
            f.line([(x, y), next], colour, glow, 0.004, true)
        }
    }

    static func strobeLattice(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 8
        f.look.tile = 2
        f.look.decay = 0.93
        f.look.zoom = 1.004
        let colour = f.colour(m.time * 0.1)
        let other = f.colour(m.time * 0.1 + 0.5)
        if m.beat {
            f.disc(0, 0, 0.7, 8, m.time, colour, 1, other, 0.5, true)
        }
        f.ring(0, 0, 0.3 + 0.2 * f.kick(), 8, m.time * 0.5, other, 1, 0.03, true)
        f.ring(0, 0, 0.62 + 0.2 * f.kick(), 8, -m.time * 0.3, colour, 0.8, 0.02, true)
    }

    static func heartbeat(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dx = 0.012
        f.look.decay = 0.985
        // The line is drawn at one end and carried across by the picture itself.
        let colour = f.colour(m.time * 0.03)
        let beat = f.kick()
        var trace = [(Float, Float)](repeating: (0, 0), count: 12)
        for at in 0..<12 {
            let t = Float(at) / 11
            let shape: Float = sinf(t * 12 + m.time * 40) * 0.2 * beat + m.right[at * 16] * 0.35
            trace[at] = (asp - 0.16 + t * 0.16, shape)
        }
        f.line(trace, colour, 1, 0.02, true)
    }

    static func vortexSea(_ f: MilkFrame) {
        let m = f.music
        f.look.driftX = SIMD3<Float>(0.006, 9, m.time * 0.7)
        f.look.driftY = SIMD3<Float>(0.006, 7, -m.time * 0.6)
        f.look.rot = 0.008
        f.look.decay = 0.985
        let colour = f.colour(m.time * 0.05)
        f.ring(0, 0, 0.3 + 0.2 * min(m.bassAtt, 2), 40, m.time * 0.2, colour, 0.5, 0.012, true)
        f.wave(MilkWave(mode: 8, hue: m.time * 0.05 + 0.4, alpha: 0.7, width: 0.012))
    }

    static func sineGarden(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.zoom = 1.006
        f.look.decay = 0.955
        for stem in 0..<9 {
            let i = Float(stem)
            let x: Float = (i / 8 * 2 - 1) * asp * 0.9
            let top: Float = -0.9 + 1.3 * f.level(i / 9)
            let sway: Float = 0.1 * sinf(m.time + i)
            let colour = f.colour(i / 9 + m.time * 0.02)
            f.line([(x, -1), (x + sway * 0.5, (-1 + top) * 0.5), (x + sway, top)], colour, 0.7, 0.008, true)
            f.disc(x + sway, top, 0.05 + 0.04 * f.kick(), 6, m.time + i, colour, 0.8, colour, 0, true)
        }
    }

    static func stormCell(_ f: MilkFrame) {
        let m = f.music
        f.look.warp = 1.8
        f.look.blur = 0.14
        f.look.decay = 0.975
        f.look.paletteMap = 0.3
        if m.beat {
            // A bolt finds its own way down.
            var x: Float = (f.random() - 0.5) * 2.4
            var bolt = [(Float, Float)](repeating: (0, 0), count: 14)
            for at in 0..<14 {
                let y: Float = 1 - Float(at) / 13 * 2
                x += (f.random() - 0.5) * 0.22
                bolt[at] = (x, y)
            }
            let colour = f.colour(m.time * 0.1)
            f.line(bolt, colour, 1, 0.03, true)
            f.spot(bolt[0].0, 0.7, 0.8, colour, 0.5)
        }
        for cloud in 0..<4 {
            let i = Float(cloud)
            let colour = f.colour(m.time * 0.02 + 0.5 + i * 0.1)
            let cx: Float = 1.4 * sinf(m.time * (0.11 + 0.03 * i) + i * 1.7)
            let cy: Float = 0.65 + 0.15 * cosf(m.time * 0.2 + i)
            f.spot(cx, cy, 0.35 + 0.15 * f.level(i / 4), colour, 0.09)
        }
    }

    static func kaleidoWave(_ f: MilkFrame) {
        let m = f.music
        f.look.fold = 12
        f.look.zoom = 1
        f.look.rot = 0.012
        f.look.decay = 0.93
        f.wave(MilkWave(mode: 4, hue: m.time * 0.1, alpha: 0.9, scale: 1.2, param: 0.4, y: -0.08, width: 0.014))
    }

    static func liquidLadder(_ f: MilkFrame) {
        let m = f.music
        f.look.sy = 1.008 + 0.012 * min(m.bassAtt, 2)
        f.look.sx = 0.998
        f.look.decay = 0.95
        for rung in 0..<7 {
            let i = Float(rung)
            let x: Float = 0.9 * sinf(m.time * 0.3 + i * 0.5)
            let y: Float = (i / 3 - 1) * 0.72 + 0.06 * sinf(m.time * 0.7 + i)
            let colour = f.colour(i / 7 + m.time * 0.03)
            f.line([(x - 0.3, y), (x + 0.3, y)], colour, 0.5, 0.02 + 0.02 * f.level(i / 7), true)
        }
    }

    static func pinwheel(_ f: MilkFrame) {
        let m = f.music
        f.look.rot = 0.06 + 0.04 * min(m.bassAtt, 2)
        f.look.decay = 0.9
        f.look.rotAng = SIMD3<Float>(0.01, 4, m.time)
        for blade in 0..<4 {
            let a = Float(blade) * pi * 0.5
            let colour = f.colour(Float(blade) * 0.25 + m.time * 0.04)
            f.line([(0, 0), (0.9 * cosf(a), 0.9 * sinf(a))], colour, 0.85, 0.03, true)
        }
    }

    // Gufy's own. A halo of the spectrum, each band a lobe round the middle, mirrored so it closes on itself, and a thin ring on the kick.
    static func gufyHalo(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.008 + 0.02 * f.kick()
        f.look.rot = 0.004 * sinf(m.time * 0.17)
        f.look.decay = 0.955
        f.look.blur = 0.08
        var points = [(Float, Float)](repeating: (0, 0), count: 97)
        for at in 0..<97 {
            let a = Float(at) / 96 * tau
            let band = f.level(abs(a / pi - 1))
            let r: Float = 0.42 + 0.22 * band + 0.04 * min(m.bassAtt, 2)
            points[at] = (r * cosf(a), r * sinf(a))
        }
        let colour = f.colour(m.time * 0.04)
        f.line(points, colour, 0.85, 0.016, true)
        let second = f.colour(m.time * 0.04 + 0.5)
        f.ring(0, 0, 0.2 + 0.1 * f.kick(), 48, 0, second, 0.5, 0.01, true)
    }

    // Gufy's own: soft lights in the cover's colours drifting like the player's liquid glass, swelling with their bands, and a ripple on the beat.
    static func gufyGlass(_ f: MilkFrame) {
        let m = f.music
        f.look.zoom = 1.003
        f.look.warp = 1.2
        f.look.warpScale = 0.8
        f.look.decay = 0.985
        f.look.blur = 0.3
        for blob in 0..<6 {
            let i = Float(blob)
            let x: Float = 1.3 * sinf(m.time * (0.07 + 0.02 * i) + i * 2.1)
            let y: Float = 0.7 * cosf(m.time * (0.09 + 0.015 * i) + i * 1.3)
            let colour = f.colour(i / 6 + m.time * 0.02)
            f.spot(x, y, 0.18 + 0.16 * f.level(i / 6), colour, 0.22)
        }
        if m.beat {
            let colour = f.colour(m.time * 0.05 + 0.25)
            f.ring(0, 0, 0.12, 40, 0, colour, 0.35, 0.02, true)
        }
    }

    // Gufy's own: the spectrum along the foot with a ball bouncing on each band, all of it rising slowly away as trails.
    static func gufyBounce(_ f: MilkFrame) {
        let m = f.music
        let asp = f.aspect
        f.look.dy = 0.006
        f.look.decay = 0.93
        var points = [(Float, Float)](repeating: (0, 0), count: 48)
        for at in 0..<48 {
            let t = Float(at) / 47
            points[at] = ((t * 2 - 1) * asp * 0.92, -0.85 + 0.55 * f.level(t))
        }
        let colour = f.colour(m.time * 0.05)
        f.line(points, colour, 0.9, 0.014, true)
        for ball in 0..<8 {
            let t = (Float(ball) + 0.5) / 8
            let x: Float = (t * 2 - 1) * asp * 0.92
            let y: Float = -0.85 + 0.55 * f.level(t) + 0.08 + 0.05 * f.kick()
            let tint = f.colour(t + m.time * 0.03)
            f.disc(x, y, 0.035, 16, 0, tint, 0.95, tint, 0, true)
        }
    }
}
