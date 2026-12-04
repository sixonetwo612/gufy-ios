import XCTest
@testable import GufyPlayer

// A maker that only counts the songs it was asked to warm.
private final class RecordingMaker: BlendMaker, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var warmed: Int { lock.lock(); defer { lock.unlock() }; return count }

    func make(out: BlendSong, in incoming: BlendSong, position: Double, options: AutoMixOptions) async throws -> MadeBlend {
        throw BlendError.noOriginal
    }

    func warm(_ songs: [BlendSong]) async {
        lock.lock(); count += songs.count; lock.unlock()
    }
}

@MainActor
final class AutoMixWarmTests: XCTestCase {
    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
    private let offline = NetworkState(isOnline: false, isExpensive: false, isConstrained: false, onWiFi: false)
    private let song = BlendSong(identity: "a", file: URL(fileURLWithPath: "/tmp/a"), isOriginal: true, duration: 100)

    private func model(_ maker: BlendMaker, enabled: Bool) -> AutoMixModel {
        let defaults = UserDefaults(suiteName: "automix.warm.tests")!
        defaults.removePersistentDomain(forName: "automix.warm.tests")
        let m = AutoMixModel(maker: maker, isFake: false, defaults: defaults)
        m.enabled = enabled
        return m
    }

    func testWarmDoesNothingWhenDisabled() async throws {
        let maker = RecordingMaker()
        model(maker, enabled: false).warm([song], network: wifi)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(maker.warmed, 0)
    }

    func testWarmDoesNothingOffline() async throws {
        let maker = RecordingMaker()
        model(maker, enabled: true).warm([song], network: offline)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(maker.warmed, 0)
    }

    func testWarmReachesTheMakerWhenAllowed() async throws {
        let maker = RecordingMaker()
        model(maker, enabled: true).warm([song], network: wifi)
        // It runs in the background at low priority, so a busy test machine can take seconds to get to it.
        let end = Date().addingTimeInterval(20)
        while maker.warmed == 0 && Date() < end { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(maker.warmed, 1)
    }

    // ServerBlendMaker needs a real client, so its once-per-song rule is tested through the helper.
    func testWarmedSetAcceptsAHashOnce() {
        var set = WarmedSet()
        XCTAssertTrue(set.insert("h1"))
        XCTAssertFalse(set.insert("h1"))
        XCTAssertTrue(set.insert("h2"))
    }
}
