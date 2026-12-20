import XCTest
@testable import GufyPlayer

// Pins the neighbour ribbons, the pieces strip and the booklet covers.
final class SkinExtrasTests: XCTestCase {

    private func album(_ id: String, year: Int?) -> Album {
        Album(id: id, title: "T\(id)", artist: "A", year: year, thumb: nil, addedAt: 0, tracks: [])
    }

    private func asset(_ letter: String) -> ArtAsset {
        ArtAsset(sha256: String(repeating: letter, count: 64), type: .png, w: 10, h: 15)
    }

    private func assetJSON(_ letter: String) -> String {
        #"{"sha256":"\#(String(repeating: letter, count: 64))","type":"png","w":10,"h":15}"#
    }

    private func bareAlbum(pendant: ArtAsset? = nil, pieces: [ArtPiece] = []) -> ArtAlbum {
        ArtAlbum(artist: "A", album: "B", keys: ["b"], base: "b", pendant: pendant, pieces: pieces)
    }

    // MARK: neighbourAlbums

    func testNeighbourAlbums() {
        let a = album("A", year: 2024), b = album("B", year: 2023), c = album("C", year: 2022), d = album("D", year: 2021)
        let shuffled = [c, a, d, b]
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "A", in: shuffled).map(\.id), ["C", "B"])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "B", in: shuffled).map(\.id), ["D", "C"])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "C", in: shuffled).map(\.id), ["B", "D"])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "D", in: shuffled).map(\.id), ["B", "C"])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "x", in: shuffled).map(\.id), [])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: nil, in: shuffled).map(\.id), [])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "A", in: [a]).map(\.id), [])
        XCTAssertEqual(SkinModelFactory.neighbourAlbums(of: "A", in: [a, b]).map(\.id), ["B"])
    }

    // MARK: strip

    func testStrip() {
        let p = asset("a"), q = asset("b"), r = asset("c")
        let pq = ArtPiece(name: nil, image: q), pr = ArtPiece(name: nil, image: r)

        let one = bareAlbum(pendant: p, pieces: [pq, pr]).strip
        XCTAssertEqual(one.map(\.image.sha256), [p.sha256, q.sha256, r.sha256])
        XCTAssertNil(one[0].name)

        let two = bareAlbum(pendant: p, pieces: [ArtPiece(name: "Bell", image: p), pq]).strip
        XCTAssertEqual(two.map(\.image.sha256), [p.sha256, q.sha256])
        XCTAssertEqual(two[0].name, "Bell")

        XCTAssertTrue(bareAlbum(pendant: p).strip.isEmpty)
        XCTAssertEqual(bareAlbum(pieces: [pq, pr]).strip.map(\.image.sha256), [q.sha256, r.sha256])
        XCTAssertTrue(bareAlbum(pieces: [pq, pq]).strip.isEmpty)
    }

    // MARK: decoding

    func testPiecesDecodeAndAreOptional() throws {
        let with = #"{"artist":"A","album":"B","keys":["b"],"base":"b","pieces":[{"name":"Bell","image":"#
            + assetJSON("a") + #"},{"name":"Bad"},{"image":"# + assetJSON("b") + "}]}"
        let without = #"{"artist":"A","album":"B","keys":["b"],"base":"b"}"#
        let decoded = try JSONDecoder().decode(ArtAlbum.self, from: Data(with.utf8))
        XCTAssertEqual(decoded.pieces.count, 2)
        XCTAssertEqual(decoded.pieces.map(\.name), ["Bell", nil])
        let plain = try JSONDecoder().decode(ArtAlbum.self, from: Data(without.utf8))
        XCTAssertTrue(plain.pieces.isEmpty)
        let blobs = ArtManifest(albums: [decoded]).allBlobs
        XCTAssertTrue(blobs.contains(String(repeating: "a", count: 64)))
        XCTAssertTrue(blobs.contains(String(repeating: "b", count: 64)))
    }

    // MARK: bookletCovers

    func testBookletCoversWithoutArt() {
        let covers = SkinModelFactory.bookletCovers(art: nil, own: [])
        XCTAssertEqual(covers.map(\.caption), ["Cover"])
    }

    func testBookletCoversInPageOrder() {
        var art = bareAlbum()
        art.era = ArtEra(title: "E", image: asset("a"))
        art.altCovers = [asset("b"), asset("c")]
        let covers = SkinModelFactory.bookletCovers(art: art, own: [URL(fileURLWithPath: "/x.jpg")])
        XCTAssertEqual(covers.map(\.caption),
                       ["Cover", "Era picture", "Alternate cover 1", "Alternate cover 2", "Your picture 1"])
        XCTAssertEqual(Set(covers.map(\.id)).count, covers.count)
    }
}
