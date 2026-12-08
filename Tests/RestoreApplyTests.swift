import XCTest
@testable import GufyPlayer

// After a settings restore the live models must show the restored values at once (no reopening the app).
@MainActor
final class RestoreApplyTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "gufy.tests.restoreApply"

    override func setUp() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    // A good restore calls the one "apply restored settings" step exactly once, after the values are stored.
    func testARestoreCallsTheApplyStepOnce() async throws {
        let store = FakeSettingsStore()
        let snapshot = SettingsSnapshot(savedAt: 1, values: ["look.theme": .string("midnight")])
        _ = try await store.write(base: 0, body: SettingsBackup.encode(snapshot))
        let model = SettingsBackupModel(client: nil, isSignedIn: { true }, isFake: true, store: store, defaults: defaults)
        var calls = 0
        var themeSeenInStorage: String?
        model.onRestored = { [defaults] in
            calls += 1
            themeSeenInStorage = defaults?.string(forKey: "look.theme")
        }
        await model.doRestore()
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(themeSeenInStorage, "midnight")
    }

    // Nothing on the server: nothing restored, so the step is not called.
    func testNoBackupMeansNoApplyStep() async {
        let model = SettingsBackupModel(client: nil, isSignedIn: { true }, isFake: true, store: FakeSettingsStore(), defaults: defaults)
        var calls = 0
        model.onRestored = { calls += 1 }
        await model.doRestore()
        XCTAssertEqual(calls, 0)
    }

    func testLooksReloadFromStorage() {
        let store = LookStore(defaults: defaults)
        XCTAssertEqual(store.theme, .velvet)
        defaults.set("midnight", forKey: LookKeys.theme)
        defaults.set(true, forKey: LookKeys.flat)
        store.reloadFromDefaults()
        XCTAssertEqual(store.theme, .midnight)
        XCTAssertTrue(store.flat)
    }

    func testEqualizerReloadsFromStorage() throws {
        let eq = EqualizerModel(defaults: defaults, isFake: false, persists: true)
        XCTAssertFalse(eq.settings.enabled)
        var restored = EQSettings()
        restored.enabled = true
        restored.preamp = 3
        defaults.set(try JSONEncoder().encode(restored), forKey: "eq.settings.v1")
        eq.reloadFromDefaults()
        XCTAssertTrue(eq.settings.enabled)
        XCTAssertEqual(eq.settings.preamp, 3, accuracy: 0.01)
    }

    func testEdgeLineReloadsFromStorage() throws {
        let edge = EdgeVizModel(defaults: defaults, isFake: false)
        XCTAssertEqual(edge.settings.style, .off)
        defaults.set(try JSONEncoder().encode(EdgeVizSettings(style: .mist)), forKey: "edgeviz.settings.v1")
        edge.reloadFromDefaults()
        XCTAssertEqual(edge.settings.style, .mist)
    }

    func testAutoMixReloadsFromStorage() {
        let mix = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        XCTAssertTrue(mix.enabled)
        defaults.set(false, forKey: AutoMixModel.enabledKey)
        defaults.set(true, forKey: AutoMixModel.gaplessKey)
        mix.reloadFromDefaults()
        XCTAssertFalse(mix.enabled)
        XCTAssertTrue(mix.gapless)
    }
}
