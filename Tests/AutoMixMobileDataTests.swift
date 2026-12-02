import XCTest
@testable import GufyPlayer

// AutoMix on mobile data: blockReason with the setting on and off.
@MainActor
final class AutoMixMobileDataTests: XCTestCase {
    private func model(mobileData: Bool) -> AutoMixModel {
        // A private settings store, so the tests leave nothing behind.
        let defaults = UserDefaults(suiteName: "automix.mobiledata.tests")!
        defaults.removePersistentDomain(forName: "automix.mobiledata.tests")
        let m = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        m.mobileData = mobileData
        return m
    }

    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
    private let cellular = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)
    private let lowData = NetworkState(isOnline: true, isExpensive: true, isConstrained: true, onWiFi: false)

    func testDefaultIsOff() {
        XCTAssertFalse(model(mobileData: false).mobileData)
    }

    func testWifiAlwaysAllowed() {
        XCTAssertNil(model(mobileData: false).blockReason(network: wifi))
        XCTAssertNil(model(mobileData: true).blockReason(network: wifi))
    }

    func testCellularNeedsTheSetting() {
        XCTAssertEqual(model(mobileData: false).blockReason(network: cellular), "not on wifi")
        XCTAssertNil(model(mobileData: true).blockReason(network: cellular))
    }

    func testLowDataModeAlwaysBlocks() {
        XCTAssertNotNil(model(mobileData: false).blockReason(network: lowData))
        XCTAssertEqual(model(mobileData: true).blockReason(network: lowData), "low data mode")
    }
}
