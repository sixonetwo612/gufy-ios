import XCTest
@testable import GufyPlayer

final class DownloadPlanTests: XCTestCase {
    private func group(_ key: String, _ keys: [String], added: Double, kind: DownloadKind = .album) -> DownloadGroup {
        return DownloadGroup(kind: kind, key: key, title: "T", subtitle: "", thumb: nil, trackKeys: keys,
                             addedAt: Date(timeIntervalSince1970: added))
    }

    private func song(_ key: String, _ bytes: Int64) -> DownloadedSong {
        return DownloadedSong(trackKey: key, variantTag: "o", fileName: key + ".m4a", bytes: bytes)
    }

    // MARK: missing

    func testMissingOldestGroupFirstSkipsDoneAndDuplicates() {
        let a = group("a", ["1", "2"], added: 1)
        let b = group("b", ["2", "3"], added: 2)
        XCTAssertEqual(DownloadPlan.missing(groups: [a, b], done: ["1"]), ["2", "3"])
    }

    func testMissingOrdersByAddedAtNotArrayPosition() {
        let a = group("a", ["1"], added: 5)
        let b = group("b", ["2"], added: 1)
        XCTAssertEqual(DownloadPlan.missing(groups: [a, b], done: []), ["2", "1"])
    }

    func testMissingTiesKeepArrayOrder() {
        let a = group("a", ["1"], added: 3)
        let b = group("b", ["2"], added: 3)
        let c = group("c", ["3"], added: 3)
        XCTAssertEqual(DownloadPlan.missing(groups: [c, a, b], done: []), ["3", "1", "2"])
    }

    func testMissingOfNothingIsEmpty() {
        XCTAssertEqual(DownloadPlan.missing(groups: [], done: []), [])
    }

    // MARK: unused

    func testUnusedFindsSongsNoGroupLists() {
        let a = group("a", ["1"], added: 1)
        let result = DownloadPlan.unused(groups: [a], songs: [song("1", 10), song("9", 20)])
        XCTAssertEqual(result, [song("9", 20)])
    }

    func testUnusedKeepsOrder() {
        let a = group("a", ["5"], added: 1)
        let result = DownloadPlan.unused(groups: [a], songs: [song("9", 1), song("5", 1), song("3", 1), song("7", 1)])
        XCTAssertEqual(result.map { $0.trackKey }, ["9", "3", "7"])
    }

    // MARK: progress

    func testProgressCountsDistinctKeys() {
        let g = group("a", ["1", "2", "2", "3"], added: 1)
        let p = DownloadPlan.progress(of: g, songs: ["1": song("1", 100), "3": song("3", 50)])
        XCTAssertEqual(p, DownloadProgress(done: 2, total: 3, bytes: 150))
        XCTAssertFalse(p.isComplete)
    }

    func testProgressCompleteWhenAllPresent() {
        let g = group("a", ["1", "2"], added: 1)
        let p = DownloadPlan.progress(of: g, songs: ["1": song("1", 1), "2": song("2", 2), "9": song("9", 500)])
        XCTAssertEqual(p, DownloadProgress(done: 2, total: 2, bytes: 3))
        XCTAssertTrue(p.isComplete)
    }

    func testProgressOfEmptyGroupIsNotComplete() {
        let g = group("a", [], added: 1)
        let p = DownloadPlan.progress(of: g, songs: ["1": song("1", 1)])
        XCTAssertEqual(p, DownloadProgress(done: 0, total: 0, bytes: 0))
        XCTAssertFalse(p.isComplete)
    }

    // MARK: pause

    private func net(online: Bool = true, expensive: Bool = false, constrained: Bool = false,
                     wifi: Bool = false) -> NetworkState {
        return NetworkState(isOnline: online, isExpensive: expensive, isConstrained: constrained, onWiFi: wifi)
    }

    func testOfflineModeComesFirst() {
        XCTAssertEqual(DownloadPlan.pause(network: net(online: false), useMobileData: true, offlineMode: true), .offlineMode)
        XCTAssertEqual(DownloadPlan.pause(network: net(wifi: true), useMobileData: false, offlineMode: true), .offlineMode)
    }

    func testNoNetwork() {
        XCTAssertEqual(DownloadPlan.pause(network: net(online: false), useMobileData: true, offlineMode: false), .noNetwork)
    }

    func testNoNetworkBeatsConstrained() {
        XCTAssertEqual(DownloadPlan.pause(network: net(online: false, constrained: true), useMobileData: false,
                                          offlineMode: false), .noNetwork)
    }

    func testLowDataModeEvenWithMobileDataAllowed() {
        XCTAssertEqual(DownloadPlan.pause(network: net(constrained: true, wifi: true), useMobileData: true,
                                          offlineMode: false), .lowDataMode)
    }

    func testCellularWithoutMobileDataNeedsWiFi() {
        XCTAssertEqual(DownloadPlan.pause(network: net(expensive: true), useMobileData: false, offlineMode: false), .needsWiFi)
    }

    func testHotspotWiFiCountsAsMobile() {
        XCTAssertEqual(DownloadPlan.pause(network: net(expensive: true, wifi: true), useMobileData: false,
                                          offlineMode: false), .needsWiFi)
    }

    func testHotspotWiFiAllowedWithMobileData() {
        XCTAssertNil(DownloadPlan.pause(network: net(expensive: true, wifi: true), useMobileData: true, offlineMode: false))
    }

    func testNotOnWiFiNeedsWiFiWithoutMobileData() {
        XCTAssertEqual(DownloadPlan.pause(network: net(), useMobileData: false, offlineMode: false), .needsWiFi)
    }

    func testPlainWiFiMayRun() {
        XCTAssertNil(DownloadPlan.pause(network: net(wifi: true), useMobileData: false, offlineMode: false))
    }

    func testCellularWithMobileDataMayRun() {
        XCTAssertNil(DownloadPlan.pause(network: net(expensive: true), useMobileData: true, offlineMode: false))
    }

    // MARK: texts

    func testPauseTexts() {
        XCTAssertEqual(DownloadPlan.text(for: .noNetwork), "Waiting for a connection")
        XCTAssertEqual(DownloadPlan.text(for: .lowDataMode), "Paused in Low Data Mode")
        XCTAssertEqual(DownloadPlan.text(for: .needsWiFi), "Waiting for Wi-Fi")
        XCTAssertEqual(DownloadPlan.text(for: .offlineMode), "Paused while Offline mode is on")
    }

    // MARK: sizeText

    func testSizeText() {
        XCTAssertEqual(DownloadPlan.sizeText(0), "0 MB")
        XCTAssertEqual(DownloadPlan.sizeText(499_999), "0 MB")
        XCTAssertEqual(DownloadPlan.sizeText(500_000), "1 MB")
        XCTAssertEqual(DownloadPlan.sizeText(12_400_000), "12 MB")
        XCTAssertEqual(DownloadPlan.sizeText(999_499_999), "999 MB")
        XCTAssertEqual(DownloadPlan.sizeText(999_999_999), "1.0 GB")
        XCTAssertEqual(DownloadPlan.sizeText(1_000_000_000), "1.0 GB")
        XCTAssertEqual(DownloadPlan.sizeText(1_250_000_000), "1.3 GB")
    }
}
