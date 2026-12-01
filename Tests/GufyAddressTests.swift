import XCTest
@testable import GufyPlayer

final class GufyAddressTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"
    private let away = "https://gufy.example.com"

    private func freshStore() -> GufyAddressStore {
        let defaults = UserDefaults(suiteName: "gufy-address-tests-\(UUID().uuidString)")!
        return GufyAddressStore(defaults: defaults)
    }

    private func picker(home: String, away: String) -> GufyAddressPicker {
        let store = freshStore()
        store.home = home
        store.away = away
        return GufyAddressPicker(store: store, session: StubURLProtocol.session(), log: { _ in })
    }

    func testNormalizeTrimsAddsSchemeAndDropsSlash() {
        XCTAssertEqual(GufyAddress.normalizeHome("  192.168.1.10:6612/  "), "http://192.168.1.10:6612")
        XCTAssertEqual(GufyAddress.normalizeHome("http://192.168.1.10:6612///"), "http://192.168.1.10:6612")
        XCTAssertEqual(GufyAddress.normalizeHome("HTTPS://gufy.example.com"), "https://gufy.example.com")
        XCTAssertEqual(GufyAddress.normalizeHome("https://gufy.example.com/music/"), "https://gufy.example.com/music")
    }

    func testNormalizeRejectsBlankAndNonsense() {
        XCTAssertNil(GufyAddress.normalizeHome(""))
        XCTAssertNil(GufyAddress.normalizeHome("   "))
        XCTAssertNil(GufyAddress.normalizeHome("two words"))
        XCTAssertNil(GufyAddress.normalizeHome("ftp://example.com"))
        XCTAssertNil(GufyAddress.normalizeHome("http://"))
        XCTAssertNil(GufyAddress.normalizeHome("http://example.com?x=1"))
    }

    func testAwayMustBeHttps() {
        XCTAssertEqual(GufyAddress.normalizeAway("gufy.example.com"), away)
        XCTAssertEqual(GufyAddress.normalizeAway("https://gufy.example.com/"), away)
        XCTAssertNil(GufyAddress.normalizeAway("http://gufy.example.com"))
        XCTAssertNil(GufyAddress.normalizeAway(""))
    }

    func testStoreKeepsAddressesAndBlankRemovesThem() {
        let store = freshStore()
        store.home = home
        XCTAssertEqual(store.usableHome, home)
        XCTAssertNil(store.usableAway)
        store.home = ""
        XCTAssertNil(store.usableHome)
    }

    func testOnlyOneAddressIsUsedWithoutAnyCheck() async {
        StubURLProtocol.reset { _ in (200, "ok") }
        let onlyHome = picker(home: home, away: "")
        let choice = await onlyHome.choose()
        XCTAssertEqual(choice, GufyAddressPicker.Choice(base: home, isHome: true))
        let onlyAway = picker(home: "", away: away)
        let other = await onlyAway.choose()
        XCTAssertEqual(other, GufyAddressPicker.Choice(base: away, isHome: false))
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testNoAddressGivesNothing() async {
        let none = picker(home: "", away: "")
        let choice = await none.choose()
        XCTAssertNil(choice)
    }

    func testHomeIsPickedWhenHealthAnswersAndRemembered() async {
        StubURLProtocol.reset { _ in (200, "ok") }
        let both = picker(home: home, away: away)
        let first = await both.choose()
        let second = await both.choose()
        XCTAssertEqual(first?.isHome, true)
        XCTAssertEqual(second?.isHome, true)
        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.count, 1, "the pick is remembered, so only one health check")
        XCTAssertEqual(requests.first?.url?.absoluteString, home + "/health")
        XCTAssertEqual(requests.first?.timeoutInterval, 2)
    }

    func testAwayIsPickedWhenHomeDoesNotAnswer() async {
        StubURLProtocol.reset { _ in (-1, "") }
        let both = picker(home: home, away: away)
        let choice = await both.choose()
        XCTAssertEqual(choice, GufyAddressPicker.Choice(base: away, isHome: false))
    }

    func testPickIsCheckedAgainAfterTheNetworkChanges() async {
        let homeUp = Flag()
        StubURLProtocol.reset { _ in homeUp.value ? (200, "ok") : (-1, "") }
        let both = picker(home: home, away: away)
        let first = await both.choose()
        XCTAssertEqual(first?.isHome, false)
        homeUp.value = true
        let stillAway = await both.choose()
        XCTAssertEqual(stillAway?.isHome, false, "no new check until the network changes")
        await both.invalidate()
        let now = await both.choose()
        XCTAssertEqual(now?.isHome, true)
    }
}

// A true/false value the stub can read while the test changes it.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
