import XCTest
import UIKit
@testable import GufyPlayer

// The rules of CoverStore: the right picture for every cover, no bigger than asked for, and nothing from the network
// when the file is there. The pictures are plain colours made here.
@MainActor
final class CoverStoreTests: XCTestCase {
    private var folder: URL!
    private var store: CoverStore!
    private let server = PlexServer(name: "Test", uri: "https://x.example.invalid", machine: "m", remote: true, token: "")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-covers-\(UUID().uuidString)")
        store = CoverStore(folder: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func picture(width: Int, height: Int, grey: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: width, height: height)
        return try XCTUnwrap(UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: grey, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }.pngData())
    }

    private func save(_ thumb: String, side: Int, _ data: Data) throws {
        let key = CoverStore.key(machine: server.machine, thumb: thumb, side: side)
        try data.write(to: folder.appendingPathComponent(key + ".img"))
    }

    // The brightness (0 to 255) of the picture's middle.
    private func grey(_ image: UIImage) throws -> Int {
        let source = try XCTUnwrap(image.cgImage)
        var pixel: [UInt8] = [0]
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(source, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        context.flush()
        return Int(pixel[0])
    }

    func testManyAtOnceEachGetTheirOwnPicture() async throws {
        for number in 0..<20 {
            try save("/c/\(number)", side: 64, picture(width: 64, height: 64, grey: CGFloat(number) / 20))
        }
        let store = self.store!
        let server = self.server
        // Twice: from disk, then from memory.
        for _ in 0..<2 {
            let loads = (0..<20).map { number in
                Task { await store.image(thumb: "/c/\(number)", side: 64, server: server) }
            }
            var last = -1
            for (number, load) in loads.enumerated() {
                let answer = await load.value
                let value = try grey(XCTUnwrap(answer, "cover \(number)"))
                XCTAssertGreaterThan(value, last, "cover \(number) must be lighter than the one before")
                last = value
            }
        }
    }

    func testTheShortSideIsWhatWasAskedFor() async throws {
        try save("/wide", side: 100, picture(width: 800, height: 400, grey: 0.5))
        let wide = await store.image(thumb: "/wide", side: 100, server: server)
        XCTAssertEqual(try XCTUnwrap(wide?.cgImage).height, 100)
        XCTAssertEqual(try XCTUnwrap(wide?.cgImage).width, 200)
        try save("/small", side: 300, picture(width: 50, height: 50, grey: 0.5))
        let small = await store.image(thumb: "/small", side: 300, server: server)
        XCTAssertEqual(try XCTUnwrap(small?.cgImage).width, 50, "never blown up")
    }

    func testACancelledLoadGivesNothingOrItsOwnPicture() async throws {
        try save("/c", side: 64, picture(width: 64, height: 64, grey: 1))
        let store = self.store!
        let server = self.server
        let load = Task { await store.image(thumb: "/c", side: 64, server: server) }
        load.cancel()
        if let image = await load.value { XCTAssertGreaterThan(try grey(image), 250) }
        // The cancelled load did not spoil the next one.
        let next = await store.image(thumb: "/c", side: 64, server: server)
        XCTAssertGreaterThan(try grey(XCTUnwrap(next)), 250)
    }

    func testABrokenFileIsNoPicture() {
        XCTAssertNil(CoverStore.decode(data: Data("no picture".utf8), side: 64))
        XCTAssertNil(CoverStore.decode(file: folder.appendingPathComponent("missing"), side: 64))
    }
}
