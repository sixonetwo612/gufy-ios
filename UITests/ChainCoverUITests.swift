import XCTest

// Chain Now Playing, songs without art: after skipping to a song of another album the cover must settle
// and stay put. It once kept swapping between the old and the new cover (an endless animation leaked
// into the cover). Uses the made-up library (-FakePlex) without made-up art, so the covers are flat tiles.
final class ChainCoverUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // The average colour (0...1 per channel) of a square patch of a screenshot, given in screen points.
    private func average(of shot: XCUIScreenshot, centre: CGPoint, half: CGFloat, screenWidth: CGFloat) -> [Double] {
        guard let cg = shot.image.cgImage else { return [] }
        let scale = CGFloat(cg.width) / screenWidth
        let rect = CGRect(x: (centre.x - half) * scale, y: (centre.y - half) * scale,
                          width: half * 2 * scale, height: half * 2 * scale).integral
        guard let part = cg.cropping(to: rect) else { return [] }
        let w = part.width, h = part.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = [Double](repeating: 0, count: 3)
        for i in 0..<(w * h) { for c in 0..<3 { sum[c] += Double(bytes[i * 4 + c]) } }
        return sum.map { $0 / Double(w * h) / 255 }
    }

    func testChainCoverStaysPutAfterSkippingToAnotherAlbum() {
        let app = XCUIApplication()
        // Playlist p1 holds songs from several albums: one skip stays in album 0, the second reaches album 1.
        app.launchArguments = ["-FakePlex", "-look.skin", "chain", "-OpenPage", "playlist:p1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()

        let play = element(app, "playlistPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()

        let now = element(app, "skin.nowplaying.chain")
        if !now.waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(now.waitForExistence(timeout: 15))

        let next = element(app, "nextButton")
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        next.tap()
        Thread.sleep(forTimeInterval: 1)
        next.tap()
        Thread.sleep(forTimeInterval: 1.5)

        // The pendant cover hangs from the top: its box is 0.56 x (0.52 of the height) wide, centred, and it
        // starts 0.28 of that height down (minus 8). Sample a patch left of the centre (the letter is in the middle).
        let size = app.windows.firstMatch.frame.size
        let boxHeight = size.height * 0.52
        let coverSide = boxHeight * 0.56
        let centre = CGPoint(x: size.width / 2 - coverSide * 0.25,
                             y: boxHeight * 0.28 - 8 + coverSide * 0.3)
        var samples: [[Double]] = []
        for i in 0..<5 {
            if i > 0 { Thread.sleep(forTimeInterval: 0.4) }
            let shot = XCUIScreen.main.screenshot()
            samples.append(average(of: shot, centre: centre, half: 8, screenWidth: size.width))
        }
        XCTAssertTrue(samples.allSatisfy { $0.count == 3 }, "could not read the screenshots")
        guard samples.allSatisfy({ $0.count == 3 }) else { return }
        for c in 0..<3 {
            let values = samples.map { $0[c] }
            let spread = (values.max() ?? 0) - (values.min() ?? 0)
            XCTAssertLessThan(spread, 0.12, "cover colour keeps changing (channel \(c)): \(samples)")
        }
    }
}
