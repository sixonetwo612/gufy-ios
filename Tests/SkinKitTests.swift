import XCTest
import SwiftUI
@testable import GufyPlayer

// The round song-shape bar turns a touch point into a fraction of the song.
final class SkinKitTests: XCTestCase {
    func testCompassPoints() {
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: -1), 0, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 1, dy: 0), 0.25, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: -1, dy: 0), 0.75, accuracy: 1e-9)
        XCTAssertEqual(SkinRing.fraction(dx: 0, dy: 0), 0, accuracy: 1e-9)
    }

    func testAlwaysBelowOne() {
        // Just left of 12 o'clock is nearly a full turn, never 1.
        let f = SkinRing.fraction(dx: -1e-12, dy: -1)
        XCTAssertGreaterThan(f, 0.99)
        XCTAssertLessThan(f, 1)
    }
}

// A look's logo stays inside the frame the look gives it.
@MainActor
final class SkinLogoFitTests: XCTestCase {
    private final class NoFiles: ArtFileSource {
        var videoAllowed = false
        func album(album: String, artist: String) -> ArtAlbum? { nil }
        func cachedFile(sha256: String, type: ArtAsset.Kind) -> URL? { nil }
        func file(sha256: String, type: ArtAsset.Kind) async -> URL? { nil }
    }

    private func size(in box: CGSize) -> CGSize {
        let still = ArtAsset(sha256: "logo", type: .png, w: 360, h: 100, alpha: true)
        let view = SkinLogoFit(logo: ArtLogo(still: still), title: "Album", source: NoFiles())
        return UIHostingController(rootView: view).sizeThatFits(in: box)
    }

    func testFitsALowBox() {
        let s = size(in: CGSize(width: 340, height: 22))
        XCTAssertLessThanOrEqual(s.height, 22.5)
        XCTAssertLessThanOrEqual(s.width, 340.5)
    }

    func testFillsAWideBox() {
        XCTAssertEqual(size(in: CGSize(width: 361, height: 211)).width, 361, accuracy: 0.5)
    }
}
