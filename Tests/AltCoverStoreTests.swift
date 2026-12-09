import UIKit
import XCTest
@testable import GufyPlayer

final class AltCoverStoreTests: XCTestCase {
    func testAddRemoveMove() {
        var index = AltCoverIndex()
        XCTAssertTrue(index.add("a.jpg", to: "k"))
        XCTAssertTrue(index.add("b.jpg", to: "k"))
        XCTAssertTrue(index.add("c.jpg", to: "k"))
        XCTAssertFalse(index.add("a.jpg", to: "k"))          // twice is kept once
        XCTAssertEqual(index.names(for: "k"), ["a.jpg", "b.jpg", "c.jpg"])
        XCTAssertTrue(index.move("c.jpg", in: "k", to: 0))
        XCTAssertEqual(index.names(for: "k"), ["c.jpg", "a.jpg", "b.jpg"])
        XCTAssertTrue(index.move("c.jpg", in: "k", to: 99))   // clamped to the end
        XCTAssertEqual(index.names(for: "k"), ["a.jpg", "b.jpg", "c.jpg"])
        XCTAssertTrue(index.remove("b.jpg", from: "k"))
        XCTAssertFalse(index.remove("b.jpg", from: "k"))
        XCTAssertEqual(index.names(for: "k"), ["a.jpg", "c.jpg"])
    }

    func testFullAlbumRefuses() {
        var index = AltCoverIndex()
        for n in 0..<AltCoverMath.maxPictures { XCTAssertTrue(index.add("\(n).jpg", to: "k")) }
        XCTAssertFalse(index.add("extra.jpg", to: "k"))
    }

    func testUsedByAnotherAlbum() {
        var index = AltCoverIndex()
        index.add("a.jpg", to: "one")
        index.add("a.jpg", to: "two")
        index.remove("a.jpg", from: "one")
        XCTAssertTrue(index.isUsed("a.jpg"))
        index.remove("a.jpg", from: "two")
        XCTAssertFalse(index.isUsed("a.jpg"))
        XCTAssertTrue(index.pictures.isEmpty)
    }

    func testEncodeDecodeRoundTripAndGarbage() {
        var index = AltCoverIndex()
        index.add("a.jpg", to: "k")
        index.add("b.jpg", to: "k")
        XCTAssertEqual(AltCoverIndex.decode(index.encoded()), index)
        XCTAssertEqual(AltCoverIndex.decode(Data("nonsense".utf8)), AltCoverIndex())
        XCTAssertEqual(AltCoverIndex.decode(nil), AltCoverIndex())
        let odd = Data(#"{"pictures":{"k":["../x.jpg","ok.jpg"]}}"#.utf8)
        XCTAssertEqual(AltCoverIndex.decode(odd).names(for: "k"), ["ok.jpg"])
    }

    private func picture(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func testSquareCrop() throws {
        let small = try XCTUnwrap(AltCoverStore.squareJPEG(from: picture(width: 400, height: 300)))
        XCTAssertEqual(UIImage(data: small)?.size, CGSize(width: 300, height: 300))
        let big = try XCTUnwrap(AltCoverStore.squareJPEG(from: picture(width: 2400, height: 1500)))
        XCTAssertEqual(UIImage(data: big)?.size, CGSize(width: 1000, height: 1000))
        XCTAssertNil(AltCoverStore.squareJPEG(from: Data("no picture".utf8)))
    }

    @MainActor
    func testStoreAddsOnceAndDeletesFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("altstore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AltCoverStore(folder: folder)
        let data = picture(width: 200, height: 100)
        let first = await store.add(data: data, to: "k")
        let again = await store.add(data: data, to: "k")
        XCTAssertTrue(first)
        XCTAssertFalse(again)
        let name = try XCTUnwrap(store.names(for: "k").first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.url(for: name).path))
        // A new store reads the saved index back.
        XCTAssertEqual(AltCoverStore(folder: folder).names(for: "k"), [name])
        store.remove(name, from: "k")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: name).path))
    }
}
