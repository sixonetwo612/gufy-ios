import XCTest
import ImageIO
@testable import GufyPlayer

// The -FakeRichArt pictures: same bytes every time, cut-outs really are cut out, and the plain
// -FakeArt fixtures stay as they were.
final class FakeRichArtTests: XCTestCase {
    private func folder(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("rich-\(name)-\(UUID().uuidString)")
    }

    // The alpha bytes of a picture file.
    private func alphas(_ url: URL) throws -> (w: Int, h: Int, a: [UInt8]) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let (w, h) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (w, h, stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] })
    }

    func testSameBytesTwiceAndCutOuts() async throws {
        let (first, second) = (folder("a"), folder("b"))
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let start = Date()
        let one = try await FakeRichArt.make(in: first)
        print("fake rich art: generated in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        let two = try await FakeRichArt.make(in: second)
        XCTAssertEqual(one.manifest, two.manifest)          // the manifest holds every file's sha256
        XCTAssertEqual(one.manifest.albums.count, 6)
        XCTAssertEqual(one.covers.count, 6)

        let album = try XCTUnwrap(one.manifest.albums.first { $0.album == FakeLibrary.albums[1].title })
        let cutOuts = [album.banner?.art, album.logo?.still, album.pendant] + album.pieces.map { $0.image }
        for asset in cutOuts {
            let asset = try XCTUnwrap(asset)
            let picture = try alphas(try XCTUnwrap(one.files[asset.sha256]))
            let (w, h) = (picture.w, picture.h)
            for corner in [0, w - 1, (h - 1) * w, h * w - 1] {
                XCTAssertEqual(picture.a[corner], 0, "\(w)x\(h) corner is not see-through")
            }
            XCTAssertTrue(picture.a.contains(255), "\(w)x\(h) has no opaque part")
        }
    }

    // Without -FakeRichArt the fixtures are the old flat blocks.
    func testPlainFixturesUnchanged() async throws {
        XCTAssertFalse(FakeRichArt.isOn)
        let (manifest, _) = try await ArtFakeFixtures.make(videos: false)
        XCTAssertEqual(manifest.albums.count, 2)
        let full = manifest.albums[1]
        XCTAssertEqual(full.altCovers.map { $0.w }, [200, 200])
        XCTAssertEqual(full.logo?.still?.w, 320)
        XCTAssertEqual(full.logo?.still?.h, 80)
        XCTAssertEqual(full.pendant?.w, 128)
        XCTAssertEqual(full.pendant?.h, 192)
        XCTAssertNil(full.banner)
    }
}
