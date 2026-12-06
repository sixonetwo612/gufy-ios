import XCTest
@testable import GufyPlayer

// Pins the rules of Core/SettingsBackup.swift (batch 7).
final class SettingsBackupTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "gufy.tests.settingsBackup"
    private let carried: (String) -> Bool = { $0.hasPrefix("t.") }

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testCaptureKeepsEachType() {
        defaults.set(true, forKey: "t.bool")
        defaults.set(1, forKey: "t.one")
        defaults.set(0.5, forKey: "t.half")
        defaults.set("dark", forKey: "t.text")
        defaults.set(["a", "b"], forKey: "t.list")
        defaults.set(Data([1, 2]), forKey: "t.data")
        defaults.set(["k": 1], forKey: "t.dict")
        defaults.set("secret", forKey: "token")
        let snapshot = SettingsBackup.capture(from: defaults, now: Date(timeIntervalSince1970: 1_000), carried: carried)
        XCTAssertEqual(snapshot.savedAt, 1_000)
        XCTAssertEqual(snapshot.format, 1)
        XCTAssertEqual(snapshot.values["t.bool"], .bool(true))
        XCTAssertEqual(snapshot.values["t.one"], .int(1), "1 is not true")
        XCTAssertEqual(snapshot.values["t.half"], .double(0.5))
        XCTAssertEqual(snapshot.values["t.text"], .string("dark"))
        XCTAssertEqual(snapshot.values["t.list"], .strings(["a", "b"]))
        XCTAssertEqual(snapshot.values["t.data"], .data(Data([1, 2])))
        XCTAssertNil(snapshot.values["t.dict"], "dictionaries are not carried")
        XCTAssertNil(snapshot.values["token"], "only carried keys")
    }

    func testJSONRoundTrip() throws {
        let snapshot = SettingsSnapshot(savedAt: 5, values: ["t.b": .bool(false), "t.i": .int(0), "t.d": .double(2),
                                                             "t.s": .string("x"), "t.a": .strings([]),
                                                             "t.x": .data(Data([0xFF, 0x00]))])
        let data = SettingsBackup.encode(snapshot)
        XCTAssertEqual(SettingsBackup.decode(data), snapshot)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"t.b\":{\"b\":false}"), text)
        XCTAssertTrue(text.contains("\"t.i\":{\"i\":0}"), text)
        XCTAssertTrue(text.contains("\"t.x\":{\"x\":\"/wA=\"}"), text)
        XCTAssertNil(SettingsBackup.decode(Data("nonsense".utf8)))
    }

    func testApplyWritesOnlyCarriedKeysOfTheSameType() {
        defaults.set(true, forKey: "t.bool")
        defaults.set("x", forKey: "t.text")
        let snapshot = SettingsSnapshot(savedAt: 0, values: [
            "t.bool": .bool(false),        // written
            "t.text": .int(3),             // wrong type: skipped
            "t.new": .double(1.5),         // nothing stored yet: written
            "token": .string("evil"),      // not carried: skipped
        ])
        XCTAssertEqual(SettingsBackup.apply(snapshot, to: defaults, carried: carried), 2)
        XCTAssertEqual(defaults.object(forKey: "t.bool") as? Bool, false)
        XCTAssertEqual(defaults.string(forKey: "t.text"), "x")
        XCTAssertEqual(defaults.double(forKey: "t.new"), 1.5)
        XCTAssertNil(defaults.object(forKey: "token"))
        XCTAssertEqual(SettingsBackup.apply(snapshot, to: defaults, carried: carried), 0, "nothing left to change")
    }

    func testANewerFormatIsNotApplied() {
        var snapshot = SettingsSnapshot(savedAt: 0, values: ["t.bool": .bool(true)])
        snapshot.format = SettingsSnapshot.currentFormat + 1
        XCTAssertEqual(SettingsBackup.apply(snapshot, to: defaults, carried: carried), 0)
        XCTAssertNil(defaults.object(forKey: "t.bool"))
    }

    func testFingerprintIgnoresTheTime() {
        let a = SettingsSnapshot(savedAt: 1, values: ["t.x": .int(1), "t.y": .bool(true)])
        var b = a
        b.savedAt = 99
        XCTAssertEqual(SettingsBackup.fingerprint(a), SettingsBackup.fingerprint(b))
        b.values["t.x"] = .int(2)
        XCTAssertNotEqual(SettingsBackup.fingerprint(a), SettingsBackup.fingerprint(b))
    }

    func testNoSecretsAreCarried() {
        for key in SettingsBackup.keys {
            let lower = key.lowercased()
            for word in ["token", "password", "address", "url", "host", "username"] {
                XCTAssertFalse(lower.contains(word), "\(key) looks like an account detail")
            }
        }
        XCTAssertEqual(SettingsBackup.serverKind, "phone", "the desktop owns \"settings\"")
    }
}
