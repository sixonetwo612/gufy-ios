import Foundation

// The -FakeArt launch argument: a made-up manifest with tiny, clearly coloured pictures, no server.
// It matches the fake library's albums by the real album key rule (ArtKey), never by hard-coded keys.
//   Fake album 1 (Aurora Vale, Glass Coast): everything. Colours: moving cover orange/magenta (square),
//     banner scene blue/teal (16:9), figure yellow (right half see-through), name logo pink (4:1) and a
//     white moving logo, era picture purple, two alternate covers green and red, pendant (silver ring, teal
//     diamond charm, transparent, 2:3) and two more pieces for the Chain "Pieces from this era" strip
//     ("Ring chain, 2022": smaller, orange charm; and one with no name: larger, pink charm). The pendant is named
//     "Teal charm, 2021" in the strip.
//   Fake album 0 (Aurora Vale, Night Orchard): only a still name logo (green, 4:1), no banner.
enum ArtFakeFixtures {
    static let fullAlbumIndex = 1
    static let logoOnlyAlbumIndex = 0

    /// Call at launch. Does nothing without -FakeArt. The files are made off the main thread.
    static func installIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains(ArtSettings.fakeArgument) else { return }
        // -FakeRichArt: the same albums with busy, photo-like pictures instead (ArtRichFixtures.swift).
        if FakeRichArt.isOn {
            FakeRichArt.install()
            return
        }
        // The still pictures first: on a cold simulator the first video can take minutes to encode.
        Task.detached(priority: .userInitiated) {
            let start = Date()
            for videos in [false, true] {
                do {
                    let (manifest, files) = try await make(videos: videos)
                    await MainActor.run { ArtStore.shared.installFixture(manifest: manifest, files: files) }
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    Log.shared.write("fake art: \(videos ? "everything" : "stills") ready ms=\(ms)")
                } catch {
                    Log.shared.write("fake art: \(videos ? "videos" : "stills") failed \(error)")
                }
            }
        }
    }

    typealias RGB = ArtFixtureMaker.RGB

    /// `videos` false leaves out the moving cover, the banner and the moving logo.
    static func make(videos: Bool = true) async throws -> (ArtManifest, [String: URL]) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("art-fake-source", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [String: URL] = [:]
        func keep(_ made: ArtFixtureMaker.Made) -> ArtAsset {
            files[made.asset.sha256] = made.url
            if let p = made.posterAsset, let u = made.posterURL { files[p.sha256] = u }
            return made.asset
        }

        let orange = RGB(r: 255, g: 140, b: 0), magenta = RGB(r: 255, g: 0, b: 200)
        let cover = !videos ? nil : keep(try await ArtFixtureMaker.plainVideo(in: folder, w: 64, h: 64, frames: 8, colors: [orange, magenta]))
        let scene = !videos ? nil : keep(try await ArtFixtureMaker.plainVideo(in: folder, w: 320, h: 180, frames: 8,
                                                              colors: [RGB(r: 0, g: 70, b: 200), RGB(r: 0, g: 150, b: 150)]))
        let yellow = RGB(r: 255, g: 230, b: 0)
        // The figure: left half solid, right half see-through (so the transparency can be seen).
        let figureFrame: (color: RGB, mask: ArtFixtureMaker.Mask) = (color: yellow, mask: ArtFixtureMaker.Mask.leftRight(left: 255, right: 0))
        let figureFrames = [(color: RGB, mask: ArtFixtureMaker.Mask)](repeating: figureFrame, count: 8)
        let figure = !videos ? nil : keep(try await ArtFixtureMaker.stackedVideo(in: folder, w: 96, h: 128, frames: figureFrames))
        let logoStill = keep(try ArtFixtureMaker.still(in: folder, w: 320, h: 80, color: RGB(r: 255, g: 80, b: 160),
                                                       alpha: 0.9, gradient: true))
        let white = RGB(r: 255, g: 255, b: 255), cyan = RGB(r: 0, g: 230, b: 255)
        // Left part opaque, right part see-through, so the logo is not a plain white box.
        let solid = ArtFixtureMaker.Mask.leftRight(left: 255, right: 90)
        var logoFrames: [(color: RGB, mask: ArtFixtureMaker.Mask)] = [(color: white, mask: solid), (color: cyan, mask: solid)]
        for _ in 0..<6 { logoFrames.append((color: white, mask: solid)) }
        let logoMotion = !videos ? nil : keep(try await ArtFixtureMaker.stackedVideo(in: folder, w: 320, h: 80, frames: logoFrames))
        let era = keep(try ArtFixtureMaker.still(in: folder, w: 200, h: 200, color: RGB(r: 140, g: 60, b: 220)))
        let altGreen = keep(try ArtFixtureMaker.still(in: folder, w: 200, h: 200, color: RGB(r: 40, g: 200, b: 60)))
        let altRed = keep(try ArtFixtureMaker.still(in: folder, w: 200, h: 200, color: RGB(r: 230, g: 40, b: 40)))
        let pendant = keep(try ArtFixtureMaker.pendant(in: folder, w: 128))
        let ringChain = keep(try ArtFixtureMaker.pendant(in: folder, w: 96, charm: RGB(r: 240, g: 140, b: 30)))
        let pinkPiece = keep(try ArtFixtureMaker.pendant(in: folder, w: 160, charm: RGB(r: 240, g: 70, b: 160)))
        let greenLogo = keep(try ArtFixtureMaker.still(in: folder, w: 320, h: 80, color: RGB(r: 40, g: 220, b: 90)))

        func entry(_ index: Int, _ build: (String, String) -> ArtAlbum) -> ArtAlbum {
            let album = FakeLibrary.albums[index]
            return build(album.title, album.artist)
        }
        func base(_ title: String, _ artist: String) -> ArtAlbum {
            ArtAlbum(artist: artist, album: title, keys: [ArtKey.key(album: title, artist: artist)],
                     base: ArtKey.base(album: title, artist: artist))
        }
        let full = entry(fullAlbumIndex) { title, artist in
            var a = base(title, artist)
            a.covers = [cover].compactMap { $0 }
            a.altCovers = [altGreen, altRed]
            if let scene, let figure { a.banner = ArtBanner(scene: scene, art: figure, artRight: 0.1, dark: 0.7) }
            a.logo = ArtLogo(still: logoStill, motion: logoMotion)
            a.era = ArtEra(title: "Fake era", image: era)
            a.pendant = pendant   // silver ring with a teal charm (transparent), for the Chain and Wheel looks
            a.pieces = [ArtPiece(name: "Teal charm, 2021", image: pendant),
                        ArtPiece(name: "Ring chain, 2022", image: ringChain),
                        ArtPiece(name: nil, image: pinkPiece)]
            return a
        }
        let logoOnly = entry(logoOnlyAlbumIndex) { title, artist in
            var a = base(title, artist)
            a.logo = ArtLogo(still: greenLogo, motion: nil)
            return a
        }
        return (ArtManifest(version: 1, generated: nil, albums: [logoOnly, full]), files)
    }
}
