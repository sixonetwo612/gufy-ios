import Foundation
import UIKit

// Settings backup to the user's own Gufy server (rules: Core/SettingsBackup.swift).
// Nothing here runs on a timer: a backup is tried when the app goes to the background, or when the user asks.
// Logs hold counts and status codes only, never an address, token, name or setting value.

// Where the one backup document lives: the real server, or a fake kept in memory (the demo and the tests).
protocol SettingsSyncStore: AnyObject, Sendable {
    func read() async throws -> (version: Int, body: Data)?
    func write(base: Int, body: Data) async throws -> SyncWriteResult
}

final class ServerSettingsStore: SettingsSyncStore {
    private let client: GufyServerClient
    init(client: GufyServerClient) { self.client = client }

    func read() async throws -> (version: Int, body: Data)? {
        return try await client.syncRead(kind: SettingsBackup.serverKind)
    }

    func write(base: Int, body: Data) async throws -> SyncWriteResult {
        return try await client.syncWrite(kind: SettingsBackup.serverKind, base: base, body: body)
    }
}

// Behaves like the server: one document, a version that counts up, a conflict when `base` is not the version.
final class FakeSettingsStore: SettingsSyncStore, @unchecked Sendable {
    private let lock = NSLock()
    private var version = 0
    private var body: Data?

    func read() async throws -> (version: Int, body: Data)? {
        lock.lock(); defer { lock.unlock() }
        guard let body = body else { return nil }
        return (version, body)
    }

    func write(base: Int, body: Data) async throws -> SyncWriteResult {
        lock.lock(); defer { lock.unlock() }
        guard base == version else { return .conflict }
        version += 1
        self.body = body
        return .saved(version: version)
    }
}

@MainActor
final class SettingsBackupModel: ObservableObject {
    static let versionKey = "backup.version"
    static let fingerprintKey = "backup.fingerprint"
    static let lastAtKey = "backup.lastAt"
    static let autoKey = "backup.auto"
    static let tooOldMessage = "Your Gufy server needs an update for settings backup"

    // When the last backup or restore worked, or nil.
    @Published private(set) var lastBackupAt: Date?
    // A plain-English line for the page (nil when there is nothing to say).
    @Published private(set) var message: String?
    @Published private(set) var isWorking = false
    @Published var autoBackup: Bool {
        didSet { defaults.set(autoBackup, forKey: Self.autoKey) }
    }

    // True in the demo: there is no sign-in there, so the page works against the fake store.
    let isFake: Bool
    private let defaults: UserDefaults
    private let store: SettingsSyncStore
    private let isSignedIn: () -> Bool
    private let now: () -> Date
    // Set when the server answered 404 to a write: no more tries until the next app start.
    private var serverTooOld = false
    // The one "apply restored settings" step: the app sets it to reload every live model from storage. Called after a good restore.
    var onRestored: (@MainActor () -> Void)?

    init(client: GufyServerClient?, isSignedIn: @escaping () -> Bool, isFake: Bool? = nil,
         store: SettingsSyncStore? = nil, defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        let fake = isFake ?? ProcessInfo.processInfo.arguments.contains("-FakePlex")
        self.isFake = fake
        self.defaults = defaults
        self.isSignedIn = isSignedIn
        self.now = now
        if let given = store {
            self.store = given
        } else if !fake, let real = client {
            self.store = ServerSettingsStore(client: real)
        } else {
            self.store = FakeSettingsStore()
        }
        autoBackup = defaults.object(forKey: Self.autoKey) as? Bool ?? true
        let at = defaults.double(forKey: Self.lastAtKey)
        lastBackupAt = at > 0 ? Date(timeIntervalSince1970: at) : nil
    }

    // Backing up needs a signed-in Gufy server (the demo has none, so it is always allowed there).
    var canUse: Bool { isFake || isSignedIn() }

    private var storedVersion: Int { defaults.integer(forKey: Self.versionKey) }

    // MARK: back up

    // Called when the app goes to the background. Does nothing unless signed in, automatic backup is on and a
    // carried setting changed since the last backup. Asks iOS for time so it can finish after the app leaves the screen.
    func backUpIfChanged() {
        guard autoBackup, canUse, !serverTooOld, !isWorking else { return }
        let snapshot = SettingsBackup.capture(from: defaults, now: now())
        if SettingsBackup.fingerprint(snapshot) == defaults.string(forKey: Self.fingerprintKey) { return }
        let ticket = BackupTicket()
        ticket.id = UIApplication.shared.beginBackgroundTask(withName: "settings-backup") { ticket.finish() }
        Task {
            await self.upload(snapshot, quiet: true)
            ticket.finish()
        }
    }

    // The button: always sends, even when nothing changed.
    func backUpNow() {
        guard canUse, !isWorking else { return }
        serverTooOld = false
        let snapshot = SettingsBackup.capture(from: defaults, now: now())
        Task { await upload(snapshot, quiet: false) }
    }

    // `quiet`: a background try shows no message when the server is simply unreachable.
    private func upload(_ snapshot: SettingsSnapshot, quiet: Bool) async {
        isWorking = true
        defer { isWorking = false }
        let body = SettingsBackup.encode(snapshot)
        do {
            var result = try await store.write(base: storedVersion, body: body)
            if result == .conflict && quiet && storedVersion == 0 {
                // This phone never backed up or restored, and the server already holds a backup (another phone's, or
                // this one's before a reinstall). An automatic backup must not wipe it before it can be restored.
                message = "There is a backup from another phone on the server. Restore it, or tap Back up now to replace it."
                Log.shared.write("settings backup status=409 kept")
                return
            }
            if result == .conflict {
                // The phone wins: it is a backup, not a merge. Take the server's version number and write over it.
                let current = try await store.read()?.version ?? 0
                result = try await store.write(base: current, body: body)
            }
            switch result {
            case .saved(let version):
                defaults.set(version, forKey: Self.versionKey)
                defaults.set(SettingsBackup.fingerprint(snapshot), forKey: Self.fingerprintKey)
                markDone()
                message = "Settings backed up."
                Log.shared.write("settings backup saved count=\(snapshot.values.count)")
            case .serverTooOld:
                serverTooOld = true
                message = Self.tooOldMessage
                Log.shared.write("settings backup status=404")
            case .conflict:
                message = "The backup changed on the server. Try again."
                Log.shared.write("settings backup status=409")
            }
        } catch let error as GufyError {
            Log.shared.write("settings backup failed status=\(error.status ?? 0)")
            if !quiet { message = error.message }
        } catch {
            Log.shared.write("settings backup failed")
            if !quiet { message = GufyError.cannotReach.message }
        }
    }

    // MARK: restore

    func restore() {
        guard canUse, !isWorking else { return }
        Task { await doRestore() }
    }

    func doRestore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            guard let found = try await store.read() else {
                message = "No backup on the server yet"
                return
            }
            guard let snapshot = SettingsBackup.decode(found.body) else {
                message = "The backup on the server could not be read."
                Log.shared.write("settings restore unreadable")
                return
            }
            if snapshot.format > SettingsSnapshot.currentFormat {
                message = "That backup is from a newer version of Gufy. Update the app first."
                return
            }
            let written = SettingsBackup.apply(snapshot, to: defaults)
            // What is stored now matches the server, so nothing needs uploading.
            let fresh = SettingsBackup.capture(from: defaults, now: now())
            defaults.set(found.version, forKey: Self.versionKey)
            defaults.set(SettingsBackup.fingerprint(fresh), forKey: Self.fingerprintKey)
            markDone()
            onRestored?()
            message = "Restored \(written) settings. Some take effect after reopening the app."
            Log.shared.write("settings restore applied count=\(written)")
        } catch let error as GufyError {
            Log.shared.write("settings restore failed status=\(error.status ?? 0)")
            message = error.message
        } catch {
            Log.shared.write("settings restore failed")
            message = GufyError.cannotReach.message
        }
    }

    private func markDone() {
        let time = now()
        defaults.set(time.timeIntervalSince1970, forKey: Self.lastAtKey)
        lastBackupAt = time
    }
}

// Keeps a short iOS background task open and ends it once (the same idea as in GufyAccountModel).
private final class BackupTicket: @unchecked Sendable {
    var id = UIBackgroundTaskIdentifier.invalid

    func finish() {
        let end = {
            if self.id != .invalid {
                UIApplication.shared.endBackgroundTask(self.id)
                self.id = .invalid
            }
        }
        if Thread.isMainThread { end() } else { DispatchQueue.main.async { end() } }
    }
}
