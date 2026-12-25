import XCTest
@testable import GufyPlayer

// The mixer's saved settings and its network rule (the model itself needs a player, so the rules are pure).
final class StemMixerModelTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "stem-mixer-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
    private let cellular = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)
    private let none = NetworkState(isOnline: false, isExpensive: false, isConstrained: false, onWiFi: false)

    func testLevelsRoundTrip() {
        let store = StemSettingsStore(defaults: freshDefaults())
        XCTAssertTrue(store.loadLevels().isFlat)
        let mine = StemLevels(voice: 0.25, drums: 0.5, bass: 0.75, other: 0)
        store.save(levels: mine)
        XCTAssertEqual(store.loadLevels(), mine)
    }

    func testSavedLevelsAreClamped() {
        let store = StemSettingsStore(defaults: freshDefaults())
        store.save(levels: StemLevels(voice: 3, drums: -1, bass: 0.5, other: 1))
        XCTAssertEqual(store.loadLevels(), StemLevels(voice: 1, drums: 0, bass: 0.5, other: 1))
    }

    func testMobileDataDefaultsOffAndSaves() {
        let store = StemSettingsStore(defaults: freshDefaults())
        XCTAssertFalse(store.loadMobileData())
        store.save(mobileData: true)
        XCTAssertTrue(store.loadMobileData())
    }

    func testStageLeanDefaultsOffAndSaves() {
        let store = StemSettingsStore(defaults: freshDefaults())
        XCTAssertFalse(store.loadStageLean())
        store.save(stageLean: true)
        XCTAssertTrue(store.loadStageLean())
    }

    func testFlatNeverFetches() {
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: true, cached: false, network: wifi, mobileData: true), .nothing)
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: true, cached: true, network: wifi, mobileData: false), .nothing)
    }

    func testWiFiFetches() {
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: false, network: wifi, mobileData: false), .download)
    }

    func testCellularNeedsOptIn() {
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: false, network: cellular, mobileData: false), .wifiOnly)
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: false, network: cellular, mobileData: true), .download)
    }

    func testCachedUsesAnyNetwork() {
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: true, network: cellular, mobileData: false), .useCache)
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: true, network: none, mobileData: false), .useCache)
    }

    func testOffline() {
        XCTAssertEqual(StemFetchRule.decide(levelsFlat: false, cached: false, network: none, mobileData: true), .offline)
    }

    func testRateLayouts() {
        XCTAssertEqual(StemRates.layout(rate: 44100)?.size, 2048)
        XCTAssertEqual(StemRates.layout(rate: 48000)?.hop, 512)
        XCTAssertEqual(StemRates.layout(rate: 96000)?.size, 4096)
        XCTAssertNil(StemRates.layout(rate: 22050))
        XCTAssertEqual(StemRates.slice(atSeconds: 1, rate: 44100, hop: 512), 86)
    }
}
