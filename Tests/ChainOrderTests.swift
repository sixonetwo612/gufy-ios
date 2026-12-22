import XCTest
@testable import GufyPlayer

// The Chain home strip puts eras with a pendant first.
final class ChainOrderTests: XCTestCase {
    private func era(_ id: String, pendant: Bool) -> HomeEra {
        let asset = ArtAsset(sha256: String(repeating: "a", count: 64), type: .png, w: 10, h: 15)
        let art = ArtAlbum(artist: "A", album: id, keys: [id], base: id, pendant: pendant ? asset : nil, pieces: [])
        return HomeEra(id: id,
                       era: SkinEraArt(title: id, albumTitle: id, artist: "A", art: art, thumb: nil, tint: nil),
                       songCount: 1, year: nil, isPlaying: false)
    }

    private func ids(_ eras: [HomeEra]) -> [String] { eras.map(\.id) }

    func testPendantsGoFirstAndOrderIsKept() {
        let eras = [era("A", pendant: false), era("B", pendant: true), era("C", pendant: false), era("D", pendant: true)]
        XCTAssertEqual(ids(ChainOrder.pendantsFirst(eras)), ["B", "D", "A", "C"])
    }

    func testNoPendantsChangesNothing() {
        let eras = [era("A", pendant: false), era("B", pendant: false)]
        XCTAssertEqual(ids(ChainOrder.pendantsFirst(eras)), ["A", "B"])
    }

    func testAllPendantsChangesNothing() {
        let eras = [era("A", pendant: true), era("B", pendant: true)]
        XCTAssertEqual(ids(ChainOrder.pendantsFirst(eras)), ["A", "B"])
    }

    func testEmpty() {
        XCTAssertTrue(ChainOrder.pendantsFirst([]).isEmpty)
    }
}
