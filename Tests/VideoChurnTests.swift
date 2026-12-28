import XCTest
import UIKit
import AVFoundation
import Metal
@testable import GufyPlayer

// Stress test for a crash on Apple's video decoder thread (CI run 52216660207). Each test works
// one of the app's two silent video views hard, so a crash names its suspect. The clips are tiny
// (10 frames, 0.4 s) so that loops happen all the time.
@MainActor
final class VideoChurnTests: XCTestCase {
    private let seconds: TimeInterval = 40
    private let alive = 4

    private var folder: URL?
    private var window: UIWindow?
    private var shown = 0
    private var failed = 0
    private var loops = 0

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
    }

    func testMotionPlayerChurn() async throws {
        let url = try await makeClip(height: 64)
        let host = try await makeWindow()
        var views: [MotionPlayerUIView] = []
        var started = 0
        var gaps = Gaps()
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if views.count == alive { drop(views.removeFirst()) }
            let view = MotionPlayerUIView()
            view.frame = frame(started)
            view.onShowing = { [weak self] in self?.shown += 1 }
            view.onFailed = { [weak self] in self?.failed += 1 }
            host.addSubview(view)
            view.start(url)
            views.append(view)
            started += 1
            try await Task.sleep(nanoseconds: gaps.next())
        }
        views.forEach { drop($0) }
        print("VIDEOCHURN a started=\(started) shown=\(shown) failed=\(failed)")
        XCTAssertGreaterThanOrEqual(shown, max(10, started / 10), "too few videos showed")
    }

    func testStackedAlphaChurn() async throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device here")
        let url = try await makeClip(height: 128)
        let host = try await makeWindow()
        var views: [StackedAlphaUIView] = []
        var started = 0
        var gaps = Gaps()
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if views.count == alive { drop(views.removeFirst()) }
            views.append(startStacked(url, in: host, slot: started))
            started += 1
            try await Task.sleep(nanoseconds: gaps.next())
        }
        views.forEach { drop($0) }
        print("VIDEOCHURN b started=\(started) shown=\(shown) failed=\(failed)")
        XCTAssertGreaterThanOrEqual(shown, max(10, started / 10), "too few videos showed")
    }

    func testStackedAlphaLooping() async throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device here")
        let url = try await makeClip(height: 128)
        let host = try await makeWindow()
        let token = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.loops += 1 }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        let views = (0..<alive).map { startStacked(url, in: host, slot: $0) }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        views.forEach { drop($0) }
        print("VIDEOCHURN c started=\(views.count) shown=\(shown) failed=\(failed) loops=\(loops)")
        XCTAssertEqual(shown, views.count, "every video shows")
        XCTAssertGreaterThanOrEqual(loops, 5 * views.count, "the videos did not keep looping")
    }

    // MARK: helpers

    // The same "random" gaps every run: 20 to 200 ms.
    private struct Gaps {
        private var seed: UInt64 = 12345
        mutating func next() -> UInt64 {
            seed = (seed &* 1_103_515_245 &+ 12345) % 2_147_483_648
            return (20 + (seed >> 16) % 181) * 1_000_000
        }
    }

    // A small H.264 clip in a temp folder. Height 128 = a stacked-alpha clip (64 colour + 64 mask).
    private func makeClip(height: Int) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("churn-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        folder = dir
        let url = dir.appendingPathComponent("clip.mp4")
        try await Self.writeClip(to: url, height: height)
        return url
    }

    // Outside the main actor: the pixel closure is run by the video writer.
    private nonisolated static func writeClip(to url: URL, height: Int) async throws {
        try await ArtFixtureMaker.writeVideo(to: url, width: 64, height: height, frameCount: 10) { number, x, y in
            if y >= 64 { return (255, 255, 255) }        // mask half: all solid
            return (UInt8(number * 25), UInt8(x * 4), 128)
        }
    }

    // A real visible window: the video views only play when they are in one and the app is active.
    private func makeWindow() async throws -> UIWindow {
        var scene: UIWindowScene?
        for _ in 0..<300 {
            if UIApplication.shared.applicationState == .active {
                scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                if scene != nil { break }
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let made = UIWindow(windowScene: try XCTUnwrap(scene, "the app never became active"))
        made.rootViewController = UIViewController()
        made.windowLevel = .alert
        made.isHidden = false
        window = made
        return made
    }

    // Where view number `slot` goes: a row of `alive` small squares.
    private func frame(_ slot: Int) -> CGRect {
        CGRect(x: CGFloat(slot % alive) * 90 + 10, y: 100, width: 80, height: 80)
    }

    private func startStacked(_ url: URL, in host: UIWindow, slot: Int) -> StackedAlphaUIView {
        let view = StackedAlphaUIView()
        view.frame = frame(slot)
        view.onShowing = { [weak self] in self?.shown += 1 }
        view.onFailed = { [weak self] in self?.failed += 1 }
        host.addSubview(view)
        view.start(url: url, asset: ArtAsset(sha256: "churn", type: .mp4, w: 64, h: 64,
                                             alpha: .stacked, frameMs: 40))
        return view
    }

    private func drop(_ view: MotionPlayerUIView) {
        view.stop()
        view.removeFromSuperview()
    }

    private func drop(_ view: StackedAlphaUIView) {
        view.stop()
        view.removeFromSuperview()
    }
}
