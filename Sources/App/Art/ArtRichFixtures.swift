import UIKit
import CoreGraphics
import CoreText

// -FakeArt together with -FakeRichArt: the same made-up manifest, but with busy, photo-like art drawn by
// code, so screenshots show whether text stays readable on real-looking pictures.
// Everything is drawn here from a fixed seed (no picture files), so two runs give the same bytes.
// Albums 0...5 get art; albums 6 and 7 get none, to show the fallbacks. No videos in this mode.
enum FakeRichArt {
    static let argument = "-FakeRichArt"
    static let isOn = ProcessInfo.processInfo.arguments.contains(argument)
        && ProcessInfo.processInfo.arguments.contains(ArtSettings.fakeArgument)

    struct Made {
        var manifest: ArtManifest
        var files: [String: URL]      // sha256 -> file
        var covers: [String: URL]     // album title -> still library cover
    }

    // Made once, off the main thread; covers and the art store both wait for it.
    private static let shared = Task.detached(priority: .userInitiated) { () -> Made? in
        let start = Date()
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        do {
            let made = try await make(in: caches.appendingPathComponent("art-fake-rich-source", isDirectory: true))
            Log.shared.write("fake art: rich ready ms=\(Int(Date().timeIntervalSince(start) * 1000))")
            return made
        } catch {
            Log.shared.write("fake art: rich failed \(error)")
            return nil
        }
    }

    static func install() {
        Task {
            guard let made = await shared.value else { return }
            await MainActor.run { ArtStore.shared.installFixture(manifest: made.manifest, files: made.files) }
        }
    }

    /// The still cover the fake library shows for an album; nil for albums without art.
    static func coverImage(title: String) async -> UIImage? {
        guard let url = await shared.value?.covers[title] else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    // MARK: the set

    private enum Job {
        case cover(String, Mood, UInt64)
        case scene(String, Mood, UInt64)
        case figure(String, UInt64)
        case logo(String, String, dark: Bool, UInt64)
        case pendant(String, points: Int, gem: UInt32, UInt64)

        var name: String {
            switch self {
            case .cover(let n, _, _), .scene(let n, _, _), .figure(let n, _), .logo(let n, _, _, _), .pendant(let n, _, _, _):
                return n
            }
        }
    }

    /// Draws every picture (several at once) and builds the manifest.
    static func make(in folder: URL) async throws -> Made {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // Album 1 (the one the screenshots open) is busy; the others cover the other nasty cases.
        let moods: [Mood] = [.bright, .busy, .saturated, .dark, .bright, .dark]
        var jobs: [Job] = []
        for i in 0..<6 {
            let seed = UInt64(100 + i * 10)
            let title = FakeLibrary.albums[i].title
            jobs.append(.cover("cover\(i)", moods[i], seed))
            // Album 1's lettering spells its era title; album 2's is the dark chrome one.
            jobs.append(.logo("logo\(i)", i == 1 ? "Fake era" : title, dark: i == 2, seed + 3))
            if i < 5 { jobs.append(.scene("scene\(i)", moods[i], seed + 1)) }
        }
        jobs += [.cover("altBright", .bright, 7), .cover("altDark", .dark, 8), .cover("era", .saturated, 9),
                 .figure("figure0", 21), .figure("figure1", 22), .figure("figure2", 23),
                 .pendant("pendant", points: 8, gem: 0x1EBEC8, 31),
                 .pendant("ringChain", points: 5, gem: 0xF08C1E, 32),
                 .pendant("pinkPiece", points: 12, gem: 0xF046A0, 33)]

        var made: [String: (URL, ArtAsset)] = [:]
        try await withThrowingTaskGroup(of: (String, URL, ArtAsset).self) { group in
            for job in jobs {
                group.addTask {
                    let (url, asset) = try draw(job, in: folder)
                    return (job.name, url, asset)
                }
            }
            for try await (name, url, asset) in group { made[name] = (url, asset) }
        }

        var files: [String: URL] = [:]
        for (url, asset) in made.values { files[asset.sha256] = url }
        func asset(_ name: String) -> ArtAsset? { made[name]?.1 }

        var albums: [ArtAlbum] = []
        var covers: [String: URL] = [:]
        for i in 0..<6 {
            let (artist, title) = (FakeLibrary.albums[i].artist, FakeLibrary.albums[i].title)
            covers[title] = made["cover\(i)"]?.0
            var a = ArtAlbum(artist: artist, album: title, keys: [ArtKey.key(album: title, artist: artist)],
                             base: ArtKey.base(album: title, artist: artist))
            if let logo = asset("logo\(i)") { a.logo = ArtLogo(still: logo, motion: nil) }
            if i < 5 {
                a.banner = ArtBanner(scene: asset("scene\(i)"), art: asset("figure\(i % 3)"), artRight: 0.1, dark: 0.7)
                a.pendant = asset(["pendant", "ringChain", "pinkPiece"][(i + 2) % 3])
            }
            if i == ArtFakeFixtures.fullAlbumIndex {
                a.altCovers = [asset("altBright"), asset("altDark")].compactMap { $0 }
                if let era = asset("era") { a.era = ArtEra(title: "Fake era", image: era) }
                if let p = asset("pendant"), let ring = asset("ringChain"), let pink = asset("pinkPiece") {
                    a.pendant = p
                    a.pieces = [ArtPiece(name: "Teal charm, 2021", image: p),
                                ArtPiece(name: "Ring chain, 2022", image: ring),
                                ArtPiece(name: nil, image: pink)]
                }
            }
            albums.append(a)
        }
        return Made(manifest: ArtManifest(version: 1, generated: nil, albums: albums), files: files, covers: covers)
    }

    private static func draw(_ job: Job, in folder: URL) throws -> (URL, ArtAsset) {
        switch job {
        case .cover(_, let mood, let seed):
            return try save(w: 1000, h: 1000, opaque: true, in: folder) { photo($0, w: 1000, h: 1000, mood: mood, seed: seed) }
        case .scene(_, let mood, let seed):
            return try save(w: 1200, h: 1600, opaque: true, in: folder) { photo($0, w: 1200, h: 1600, mood: mood, seed: seed) }
        case .figure(_, let seed):
            return try save(w: 700, h: 1400, opaque: false, in: folder) { person($0, seed: seed) }
        case .logo(_, let text, let dark, let seed):
            return try save(w: 1200, h: 400, opaque: false, in: folder) { lettering($0, text: text, dark: dark, seed: seed) }
        case .pendant(_, let points, let gem, let seed):
            return try save(w: 700, h: 1000, opaque: false, in: folder) { jewel($0, points: points, gem: gem, seed: seed) }
        }
    }

    // Draws into a bitmap whose (0, 0) is the TOP left, then saves a JPEG (opaque) or PNG (see-through).
    private static func save(w: Int, h: Int, opaque: Bool, in folder: URL,
                             _ paint: (CGContext) -> Void) throws -> (URL, ArtAsset) {
        let info: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue) else {
            throw ArtFixtureMaker.FixtureError.failed("context")
        }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        paint(ctx)
        guard let cg = ctx.makeImage() else { throw ArtFixtureMaker.FixtureError.failed("image") }
        let image = UIImage(cgImage: cg)
        guard let data = opaque ? image.jpegData(compressionQuality: 0.85) : image.pngData() else {
            throw ArtFixtureMaker.FixtureError.failed("encode")
        }
        let type: ArtAsset.Kind = opaque ? .jpg : .png
        let (url, sha) = try ArtFixtureMaker.store(data, type: type, in: folder)
        return (url, ArtAsset(sha256: sha, type: type, w: w, h: h, bytes: data.count))
    }

    // MARK: photo-like pictures (covers and scenes)

    enum Mood {
        case bright, dark, busy, saturated

        // sky top, sky middle, horizon, silhouettes, ground, lights
        var colours: [UInt32] {
            switch self {
            case .bright: return [0xDCEBFA, 0xFFFFFF, 0xFFF6DC, 0x9A9CA8, 0xF4EFE6, 0xFFFFFF]
            case .dark: return [0x020308, 0x080B16, 0x1B1420, 0x030306, 0x0A0A10, 0xC9863C]
            case .busy: return [0x0A1F3D, 0x2E6F8E, 0xF2A541, 0x0B0D12, 0x20262E, 0xFFF3C4]
            case .saturated: return [0x3A00B0, 0xE0007A, 0xFF8A00, 0x23003F, 0x7A0050, 0xFFE600]
            }
        }
    }

    private static func photo(_ ctx: CGContext, w: CGFloat, h: CGFloat, mood: Mood, seed: UInt64) {
        var rnd = Seeded(seed)
        let c = mood.colours
        let horizon = h * 0.62
        fade(ctx, [colour(c[0]), colour(c[1]), colour(c[2])], from: .zero, to: CGPoint(x: 0, y: horizon))
        // A sun or lamp behind everything, and soft clouds.
        glow(ctx, at: CGPoint(x: rnd.in(0.2, 0.8) * w, y: rnd.in(0.2, 0.45) * h), radius: w * 0.45, colour: c[5], alpha: 0.9)
        for _ in 0..<70 {
            let size = rnd.in(0.08, 0.35) * w
            ctx.setFillColor(colour(rnd.in(0, 1) > 0.5 ? c[2] : c[0], 0.12))
            ctx.fillEllipse(in: CGRect(x: rnd.in(-0.2, 1) * w, y: rnd.in(0, 0.5) * h, width: size, height: size * 0.3))
        }
        // Three rows of buildings, each nearer row darker and lower, with lit windows.
        for row in 0..<3 {
            let base = horizon + CGFloat(row) * h * 0.04
            var x: CGFloat = -20
            while x < w {
                let width = rnd.in(0.05, 0.16) * w
                let top = base - rnd.in(0.04, 0.3 - CGFloat(row) * 0.07) * h
                ctx.setFillColor(colour(c[3], 0.55 + CGFloat(row) * 0.22))
                ctx.fill(CGRect(x: x, y: top, width: width, height: h - top))
                for wy in stride(from: top + 12, to: base, by: 26) {
                    for wx in stride(from: x + 8, to: x + width - 10, by: 22) where rnd.in(0, 1) > 0.78 {
                        ctx.setFillColor(colour(c[5], rnd.in(0.5, 1)))
                        ctx.fill(CGRect(x: wx, y: wy, width: 9, height: 13))
                    }
                }
                x += width + rnd.in(0, 0.02) * w
            }
        }
        // The ground, with streaks of reflected light.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: horizon + h * 0.1, width: w, height: h))
        fade(ctx, [colour(c[4]), colour(c[3])], from: CGPoint(x: 0, y: horizon), to: CGPoint(x: 0, y: h))
        ctx.restoreGState()
        for _ in 0..<140 {
            ctx.setFillColor(colour(rnd.in(0, 1) > 0.4 ? c[5] : c[2], rnd.in(0.1, 0.7)))
            ctx.fill(CGRect(x: rnd.in(0, 1) * w, y: rnd.in(0.72, 1) * h, width: rnd.in(0.01, 0.12) * w, height: rnd.in(2, 7)))
        }
        // Bright lights in the lower half, where titles usually sit.
        for _ in 0..<9 {
            let p = CGPoint(x: rnd.in(0, 1) * w, y: rnd.in(0.55, 0.92) * h)
            glow(ctx, at: p, radius: rnd.in(0.05, 0.16) * w, colour: c[5], alpha: 0.95)
            ctx.setFillColor(colour(mood == .dark ? c[5] : 0xFFFFFF))
            ctx.fillEllipse(in: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
        }
        // The busy one: hard black and white slashes all over.
        if mood == .busy {
            for i in 0..<90 {
                ctx.setStrokeColor(colour(i % 2 == 0 ? 0xFFFFFF : 0x000000, 0.75))
                ctx.setLineWidth(rnd.in(2, 14))
                let p = CGPoint(x: rnd.in(0, 1) * w, y: rnd.in(0.25, 1) * h)
                ctx.move(to: p)
                ctx.addLine(to: CGPoint(x: p.x + rnd.in(-0.1, 0.1) * w, y: p.y + rnd.in(-0.08, 0.08) * h))
                ctx.strokePath()
            }
        }
        grain(ctx, rect: CGRect(x: 0, y: 0, width: w, height: h), alpha: 0.45, seed: seed)
    }

    // MARK: the cut-out person

    private static func person(_ ctx: CGContext, seed: UInt64) {
        var rnd = Seeded(seed)
        let coats: [UInt32] = [0x2A2F3A, 0x4A2A22, 0x1F3A30]
        let coat = coats[Int(seed) % 3]
        // Shoulders, arms, coat hem and legs as one outline (700 x 1400).
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 300, y: 320))
        body.addCurve(to: CGPoint(x: 45, y: 530), control1: CGPoint(x: 250, y: 390), control2: CGPoint(x: 70, y: 370))
        // (Line by line: addLines(between:) would start a new piece.)
        for point in [CGPoint(x: 30, y: 940), CGPoint(x: 120, y: 960),
                                CGPoint(x: 165, y: 640), CGPoint(x: 140, y: 1110), CGPoint(x: 220, y: 1110),
                                CGPoint(x: 205, y: 1400), CGPoint(x: 320, y: 1400), CGPoint(x: 350, y: 1130),
                                CGPoint(x: 385, y: 1400), CGPoint(x: 500, y: 1400), CGPoint(x: 480, y: 1110),
                                CGPoint(x: 560, y: 1110), CGPoint(x: 535, y: 640), CGPoint(x: 580, y: 960),
                                CGPoint(x: 670, y: 940), CGPoint(x: 655, y: 530)] {
            body.addLine(to: point)
        }
        body.addCurve(to: CGPoint(x: 400, y: 320), control1: CGPoint(x: 630, y: 370), control2: CGPoint(x: 450, y: 390))
        body.closeSubpath()
        let head = CGPath(ellipseIn: CGRect(x: 248, y: 80, width: 204, height: 260), transform: nil)

        for (path, top, bottom) in [(body as CGPath, coat, UInt32(0x08080A)), (head, UInt32(0xC68F72), UInt32(0x4A2E24))] {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let box = path.boundingBox
            fade(ctx, [colour(top), colour(bottom)], from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.midX, y: box.maxY))
            // Inner shading: folds of dark and light.
            // (Coat only: folds on the face look like scratches.)
            for i in 0..<(path === head ? 0 : 26) {
                ctx.setStrokeColor(colour(i % 2 == 0 ? 0x000000 : 0xFFFFFF, i % 2 == 0 ? 0.35 : 0.12))
                ctx.setLineWidth(rnd.in(8, 30))
                let p = CGPoint(x: box.minX + rnd.in(0, 1) * box.width, y: box.minY + rnd.in(0.2, 1) * box.height)
                ctx.move(to: p)
                ctx.addQuadCurve(to: CGPoint(x: p.x + rnd.in(-60, 60), y: p.y + rnd.in(60, 220)),
                                 control: CGPoint(x: p.x + rnd.in(-70, 70), y: p.y + rnd.in(0, 100)))
                ctx.strokePath()
            }
            grain(ctx, rect: box, alpha: 0.35, seed: seed)
            // Rim light: a bright line just inside the right-hand edges.
            ctx.translateBy(x: -10, y: 5)
            ctx.addPath(path)
            ctx.setStrokeColor(colour(0xBFE4FF, 0.95))
            ctx.setLineWidth(9)
            ctx.strokePath()
            ctx.restoreGState()
        }
        // Hair, a simple face, a coat opening and a neck chain.
        ctx.setFillColor(colour(0x120D0B))
        ctx.move(to: CGPoint(x: 250, y: 215))
        ctx.addCurve(to: CGPoint(x: 450, y: 215), control1: CGPoint(x: 225, y: 30), control2: CGPoint(x: 475, y: 30))
        ctx.addQuadCurve(to: CGPoint(x: 250, y: 215), control: CGPoint(x: 360, y: 90))
        ctx.fillPath()
        for x in [CGFloat(312), 388] {
            ctx.fillEllipse(in: CGRect(x: x - 17, y: 188, width: 34, height: 13))
            ctx.fill(CGRect(x: x - 26, y: 170, width: 52, height: 7))
        }
        ctx.setFillColor(colour(0x3A1C16, 0.8))
        ctx.fillEllipse(in: CGRect(x: 320, y: 268, width: 60, height: 14))
        ctx.fillEllipse(in: CGRect(x: 338, y: 232, width: 26, height: 12))
        ctx.setFillColor(colour(0xD9D4C8))
        ctx.addLines(between: [CGPoint(x: 305, y: 345), CGPoint(x: 395, y: 345), CGPoint(x: 350, y: 640)])
        ctx.fillPath()
        for i in 0...16 {
            let t = CGFloat(i) / 16
            ctx.setStrokeColor(colour(0xF0D27A))
            ctx.setLineWidth(6)
            ctx.strokeEllipse(in: CGRect(x: 270 + 160 * t - 10, y: 345 + sin(t * .pi) * 190, width: 20, height: 24))
        }
    }

    // MARK: the name logo

    private static func lettering(_ ctx: CGContext, text: String, dark: Bool, seed: UInt64) {
        var rnd = Seeded(seed)
        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 230, nil)
        let letters = CGMutablePath()
        var x: CGFloat = 0
        for unit in text.uppercased().utf16 {
            var char = unit
            var glyph = CGGlyph()
            CTFontGetGlyphsForCharacters(font, &char, &glyph, 1)
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            // Each letter leans, grows and jumps a little; y is flipped because glyphs are drawn y-up.
            var place = CGAffineTransform(translationX: x + advance.width / 2, y: rnd.in(-20, 20))
                .rotated(by: rnd.in(-0.11, 0.11))
                .scaledBy(x: rnd.in(0.95, 1.1), y: -rnd.in(0.92, 1.18))
                .translatedBy(x: -advance.width / 2, y: -80)
            if let path = CTFontCreatePathForGlyph(font, glyph, &place) { rough(path, into: letters, rnd: &rnd) }
            x += advance.width * 0.98
        }
        let box = letters.boundingBox
        guard box.width > 0 else { return }
        let scale = min(1100 / box.width, 300 / box.height)
        var fit = CGAffineTransform(translationX: 600, y: 200).scaledBy(x: scale, y: scale)
            .translatedBy(x: -box.midX, y: -box.midY)
        guard let path = letters.copy(using: &fit) else { return }

        ctx.setLineJoin(.miter)
        ctx.addPath(path)
        ctx.setStrokeColor(colour(dark ? 0x3A3D44 : 0x14060A))
        ctx.setLineWidth(dark ? 14 : 22)
        ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let stops: [UInt32] = dark ? [0x2B2E36, 0x07080A, 0x6C7280, 0x040405, 0x1A1C22]
                                   : [0xFFFFFF, 0xFFF4D6, 0xFFFFFF, 0xE8D9C0, 0xFFFFFF]
        fade(ctx, stops.map { colour($0) }, from: CGPoint(x: 0, y: 50), to: CGPoint(x: 0, y: 350))
        grain(ctx, rect: CGRect(x: 0, y: 0, width: 1200, height: 400), alpha: 0.35, seed: seed)
        ctx.restoreGState()
    }

    // Copies a glyph outline with every point nudged, so the edge looks hand-cut.
    private static func rough(_ path: CGPath, into out: CGMutablePath, rnd: inout Seeded) {
        var last = CGPoint.zero
        var random = rnd        // a local copy, so the closure below may use it
        defer { rnd = random }
        func nudge(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + random.in(-5, 5), y: p.y + random.in(-5, 5)) }
        // A straight edge is cut into short pieces so it can wobble.
        func line(to end: CGPoint) {
            for i in 1...4 {
                let t = CGFloat(i) / 4
                out.addLine(to: nudge(CGPoint(x: last.x + (end.x - last.x) * t, y: last.y + (end.y - last.y) * t)))
            }
            last = end
        }
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: out.move(to: p[0]); last = p[0]
            case .addLineToPoint: line(to: p[0])
            case .addQuadCurveToPoint: out.addQuadCurve(to: nudge(p[1]), control: nudge(p[0])); last = p[1]
            case .addCurveToPoint: out.addCurve(to: nudge(p[2]), control1: nudge(p[0]), control2: nudge(p[1])); last = p[2]
            case .closeSubpath: out.closeSubpath()
            @unknown default: break
            }
        }
    }

    // MARK: jewellery

    private static func jewel(_ ctx: CGContext, points: Int, gem: UInt32, seed: UInt64) {
        var rnd = Seeded(seed)
        let silver: [CGColor] = [colour(0xFFFFFF), colour(0x8A919E), colour(0xE6EAF0), colour(0x4C525E), colour(0xC9CED8)]
        // Fills a shape with brushed metal.
        func metal(_ path: CGPath) {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let box = path.boundingBox
            fade(ctx, silver, from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.maxX, y: box.maxY))
            grain(ctx, rect: box, alpha: 0.3, seed: seed)
            ctx.restoreGState()
        }
        // Two runs of chain from the top edge down to the charm, links turned alternately.
        for side in [CGFloat(-1), 1] {
            for i in 0..<10 {
                let t = CGFloat(i) / 9
                let centre = CGPoint(x: 350 + side * 240 * (1 - t * t), y: 20 + 350 * t)
                var turn = CGAffineTransform(translationX: centre.x, y: centre.y).rotated(by: side * t * 0.9)
                let wide: CGFloat = i % 2 == 0 ? 52 : 20
                let link = CGPath(ellipseIn: CGRect(x: -wide / 2, y: -34, width: wide, height: 68), transform: &turn)
                metal(link.copy(strokingWithWidth: 15, lineCap: .round, lineJoin: .round, miterLimit: 2))
            }
        }
        // The charm: a many-pointed metal star with facets, a gem in the middle and small studs.
        let centre = CGPoint(x: 350, y: 670)
        func at(_ radius: CGFloat, _ i: Int) -> CGPoint {
            let a = CGFloat(i) * .pi / CGFloat(points) - .pi / 2
            return CGPoint(x: centre.x + cos(a) * radius, y: centre.y + sin(a) * radius)
        }
        let star = CGMutablePath()
        star.addLines(between: (0..<points * 2).map { at($0 % 2 == 0 ? 310 : 190, $0) })
        star.closeSubpath()
        metal(star)
        for i in 0..<points * 2 {
            ctx.setFillColor(colour(i % 2 == 0 ? 0x10131A : 0xFFFFFF, rnd.in(0.15, 0.5)))
            ctx.addLines(between: [centre, at(i % 2 == 0 ? 310 : 190, i), at((i + 1) % 2 == 0 ? 310 : 190, i + 1)])
            ctx.fillPath()
        }
        metal(CGPath(ellipseIn: CGRect(x: 215, y: 535, width: 270, height: 270), transform: nil))
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: 245, y: 565, width: 210, height: 210))
        ctx.clip()
        fade(ctx, [colour(0xFFFFFF), colour(gem), colour(0x06080C)], from: CGPoint(x: 280, y: 580), to: CGPoint(x: 440, y: 770))
        ctx.restoreGState()
        for i in 0..<points * 2 {
            let p = at(155, i)
            ctx.setFillColor(colour(i % 2 == 0 ? 0xFFFFFF : gem))
            ctx.fillEllipse(in: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22))
        }
    }

    // MARK: drawing helpers

    private static func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func fade(_ ctx: CGContext, _ colours: [CGColor], from: CGPoint, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours as CFArray,
                                 locations: nil) else { return }
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func glow(_ ctx: CGContext, at p: CGPoint, radius: CGFloat, colour hex: UInt32, alpha: CGFloat) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                 colors: [colour(hex, alpha), colour(hex, 0)] as CFArray, locations: nil) else { return }
        ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
    }

    // Film grain: a small square of random greys, repeated over the rectangle.
    private static func grain(_ ctx: CGContext, rect: CGRect, alpha: CGFloat, seed: UInt64) {
        var rnd = Seeded(seed &+ 999)
        let side = 256
        var grey = [UInt8](repeating: 0, count: side * side)
        for i in grey.indices { grey[i] = UInt8(truncatingIfNeeded: rnd.next() >> 56) }
        guard let provider = CGDataProvider(data: Data(grey) as CFData),
              let tile = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                 provider: provider, decode: nil, shouldInterpolate: false,
                                 intent: .defaultIntent) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setBlendMode(.overlay)
        ctx.setAlpha(alpha)
        ctx.draw(tile, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        ctx.restoreGState()
    }

    // A small seeded random generator (SplitMix64): the same seed gives the same picture.
    private struct Seeded {
        private var state: UInt64
        init(_ seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func `in`(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low + (high - low) * CGFloat(next() >> 11) / CGFloat(1 << 53)
        }
    }
}
