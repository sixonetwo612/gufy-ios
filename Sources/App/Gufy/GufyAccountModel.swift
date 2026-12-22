import Foundation
import UIKit

// Phase 6 part A: the account on the user's own Gufy server (sign-in, token refresh, listens).
// Nothing here runs on a timer: work happens only when the user acts, a song counts as played,
// or the app becomes active or goes to the background.
// Logs never hold an address, token, name, password or song text.
@MainActor
final class GufyAccountModel: ObservableObject {
    static let usernameKey = "gufyUsername"

    // The signed-in username, or nil when signed out.
    @Published private(set) var username: String?
    // True while a sign-in, account creation or sign-out is running.
    @Published private(set) var isWorking = false
    // A plain-English problem to show under the buttons (nil when all is well).
    @Published private(set) var errorText: String?
    // How many listens wait for the server.
    @Published private(set) var listensWaiting = 0
    // "Home" or "Away": the address in use, once one was used.
    @Published private(set) var addressInUse: String?
    // The two address fields on the page.
    @Published var homeText: String
    @Published var awayText: String

    // Names this account on this server (Home address + username), so the library fingerprint is kept per account.
    var uploadScope: String {
        "\(homeText.trimmingCharacters(in: .whitespacesAndNewlines))|\(username ?? "")"
    }

    private let isFake: Bool
    private let defaults: UserDefaults
    private let addresses: GufyAddressStore
    private let queue: GufyListenQueue
    // AutoMix transition events waiting for the server (sent when made, and again when their outcome is known).
    private let transitions: AutoMixTransitionQueue
    // Set when the server refused the listens' `ended` fields: it is too old to know them, so they are
    // left out for the rest of this app run.
    private var endingsOff = false
    // After a 404 (the server has no transitions route yet) transitions are not tried again until this time.
    private var transitionsRetryAt: Date?
    // The server client. AutoMix uses it too (same sign-in, same address choice).
    let client: GufyServerClient
    // Called after every successful sign-in or new account (AutoMix forgets an old "not allowed").
    var onSignedIn: (() -> Void)?
    private let picker: GufyAddressPicker
    private let now: () -> Date
    private let network = NetworkWatcher()
    private var flushing = false

    // `isFake`: nil follows the -FakePlex launch argument. The demo makes no network calls.
    init(isFake: Bool? = nil, defaults: UserDefaults = .standard, tokens: GufyTokenStore? = nil,
         session: URLSession = .shared, queueFile: URL? = nil, transitionsFile: URL? = nil, now: @escaping () -> Date = { Date() }) {
        let fake = isFake ?? ProcessInfo.processInfo.arguments.contains("-FakePlex")
        self.isFake = fake
        self.defaults = defaults
        self.now = now
        let store = GufyAddressStore(defaults: defaults)
        addresses = store
        homeText = store.home
        awayText = store.away
        let tokenStore: GufyTokenStore = tokens ?? (fake ? MemoryTokenStore() : KeychainTokenStore())
        let chooser = GufyAddressPicker(store: store, session: session)
        picker = chooser
        client = GufyServerClient(picker: chooser, session: session, tokens: tokenStore)
        queue = GufyListenQueue(file: fake ? nil : (queueFile ?? GufyListenQueue.defaultFile()))
        transitions = AutoMixTransitionQueue(file: fake ? nil : (transitionsFile ?? AutoMixTransitionQueue.defaultFile()))
        if !fake {
            // Signed in means a saved refresh token and a saved name.
            if tokenStore.load() != nil, let name = defaults.string(forKey: Self.usernameKey) {
                username = name
            } else {
                defaults.removeObject(forKey: Self.usernameKey)
            }
            listensWaiting = queue.count
            // The network changed (Wi-Fi to mobile data): the Home or Away choice may be wrong now.
            network.start { [chooser] in
                Task { await chooser.invalidate() }
            }
            Task { [weak self] in
                await self?.client.setOnSignedOut { [weak self] in
                    Task { @MainActor in self?.serverSignedYouOut() }
                }
            }
        }
    }

    // The small line under "Gufy server" in Settings.
    // Examples: "Signed in as sam", "Not signed in".
    var statusText: String {
        if let name = username { return "Signed in as \(name)" }
        return "Not signed in"
    }

    // MARK: listens

    // Called by ListeningModel each time a play counts (the same rule as the Plex scrobble).
    // Queues one listen on disk when signed in; does nothing when signed out. Sends nothing by itself.
    func recordListen(title: String, artist: String, album: String?, seconds: Int, playedAt: Date,
                      ended: ListenEnding? = nil, endPosition: Double? = nil) {
        guard !isFake, username != nil else { return }
        guard let listen = GufyListen.make(title: title, artist: artist, album: album, seconds: seconds,
                                           playedAt: playedAt, now: now(), ended: ended,
                                           endPosition: endPosition) else { return }
        queue.add(listen)
        listensWaiting = queue.count
    }

    // MARK: transitions

    // Queues one AutoMix transition event (does nothing when signed out) and sends it at once.
    func recordTransition(_ event: AutoMixTransition) {
        guard !isFake, username != nil else { return }
        transitions.add(event)
        flush()
    }

    // The outcome of a transition is known: queue it again so the server learns it.
    func resolveTransition(id: String, outcome: TransitionOutcome, skipAfter: Double?) {
        guard !isFake, username != nil else { return }
        if transitions.resolve(id: id, outcome: outcome, skipAfter: skipAfter) { flush() }
    }

    // The listener liked the song a transition led into.
    func thumbTransition(id: String, thumb: Int) {
        guard !isFake, username != nil else { return }
        if transitions.setThumb(id: id, thumb: thumb) { flush() }
    }

    // True when signed in, so the player knows whether making events is worth it.
    var canRecordTransitions: Bool { !isFake && username != nil }

    // Sends the queued listens in batches when signed in. Called when the app becomes active,
    // when it goes to the background, and right after signing in. Never on a timer.
    func flush() {
        guard !isFake, username != nil, !flushing, queue.count > 0 || transitions.count > 0 else { return }
        flushing = true
        // Asks iOS for a little time so a flush that starts as the app goes to the background can finish.
        let ticket = BackgroundTicket()
        ticket.id = UIApplication.shared.beginBackgroundTask(withName: "gufy-listens") {
            ticket.finish()
        }
        Task { [weak self] in
            await self?.sendQueued()
            await self?.sendQueuedTransitions()
            self?.flushing = false
            ticket.finish()
        }
    }

    private func sendQueued() async {
        var sent = 0
        while true {
            let batch = queue.nextBatch()
            if batch.isEmpty { break }
            do {
                _ = try await client.sendListens(batch, withEndings: !endingsOff)
                queue.remove(ids: batch.map { $0.id })
                sent += batch.count
            } catch let error as GufyError {
                if case .invalid = error {
                    // An older server refuses the new `ended` fields. Try once more without them.
                    if !endingsOff, batch.contains(where: { $0.ended != nil || $0.endPosition != nil }) {
                        do {
                            _ = try await client.sendListens(batch, withEndings: false)
                            endingsOff = true
                            Log.shared.write("gufy listens endings off (server too old)")
                            queue.remove(ids: batch.map { $0.id })
                            sent += batch.count
                            continue
                        } catch let again as GufyError {
                            guard case .invalid = again else { break }
                        } catch {
                            break
                        }
                    }
                    // The server refuses these listens for good; keeping them would block the rest.
                    queue.remove(ids: batch.map { $0.id })
                    Log.shared.write("gufy listens dropped=\(batch.count)")
                    continue
                }
                break
            } catch {
                break
            }
        }
        listensWaiting = queue.count
        addressInUse = await client.addressName()
        if sent > 0 || queue.count > 0 {
            Log.shared.write("gufy listens sent=\(sent) left=\(queue.count)")
        }
    }

    // Sends the transition events that changed since the server last saw them. Any problem except a
    // refused batch stops quietly and keeps the queue (a 404 means the server is not updated yet).
    private func sendQueuedTransitions() async {
        if let later = transitionsRetryAt, now() < later { return }
        var sent = 0
        var updated = 0
        while true {
            let batch = transitions.nextBatch()
            if batch.isEmpty { break }
            do {
                let done = try await client.sendTransitions(batch.map { $0.event })
                transitions.markSent(batch.map { (id: $0.event.id, revision: $0.revision) })
                sent += done.accepted
                updated += done.updated
            } catch let error as GufyError {
                if case .invalid = error {
                    transitions.remove(ids: batch.map { $0.event.id })
                    Log.shared.write("gufy transitions dropped=\(batch.count)")
                    continue
                }
                if case .server(404) = error { transitionsRetryAt = now().addingTimeInterval(900) }
                break
            } catch {
                break
            }
        }
        if sent > 0 || updated > 0 { Log.shared.write("gufy transitions sent=\(sent) updated=\(updated)") }
    }

    // MARK: the page

    // What the page checks before enabling the buttons.
    var hasAddress: Bool { addresses.usableHome != nil || addresses.usableAway != nil }

    // Saves what is typed in the two address fields (cleaned up). Returns a problem to show, or nil.
    @discardableResult
    func saveAddresses() -> String? {
        let home = homeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let away = awayText.trimmingCharacters(in: .whitespacesAndNewlines)
        var problem: String?
        if home.isEmpty {
            addresses.home = ""
        } else if let clean = GufyAddress.normalizeHome(home) {
            addresses.home = clean
            homeText = clean
        } else {
            problem = "The Home address does not look right. Try something like http://192.168.1.10:6612"
        }
        if away.isEmpty {
            addresses.away = ""
        } else if let clean = GufyAddress.normalizeAway(away) {
            addresses.away = clean
            awayText = clean
        } else if problem == nil {
            problem = "The Away address must start with https://"
        }
        // The choice between Home and Away starts again with the new addresses.
        Task { await picker.invalidate() }
        return problem
    }

    func signIn(username name: String, password: String) {
        run { client in
            try await client.signIn(username: name.trimmingCharacters(in: .whitespaces), password: password)
        }
    }

    func createAccount(username name: String, password: String, inviteCode: String) {
        let code = inviteCode.trimmingCharacters(in: .whitespaces)
        run { client in
            try await client.register(username: name.trimmingCharacters(in: .whitespaces), password: password,
                                      inviteCode: code.isEmpty ? nil : code)
        }
    }

    private func run(_ action: @escaping (GufyServerClient) async throws -> GufySession) {
        guard !isWorking else { return }
        errorText = nil
        if isFake {
            errorText = "This is the demo, so there is no server to sign in to."
            return
        }
        if let problem = saveAddresses() {
            errorText = problem
            return
        }
        isWorking = true
        Task {
            do {
                let session = try await action(client)
                defaults.set(session.user.username, forKey: Self.usernameKey)
                username = session.user.username
                addressInUse = await client.addressName()
                isWorking = false
                onSignedIn?()
                flush()
            } catch let error as GufyError {
                errorText = error.message
                isWorking = false
            } catch {
                errorText = GufyError.cannotReach.message
                isWorking = false
            }
        }
    }

    // Tells the server and forgets the sign-in here, even when the server cannot be reached.
    func signOut() {
        guard !isWorking else { return }
        isWorking = true
        Task {
            await client.signOut()
            forgetAccount()
            queue.removeAll()
            transitions.removeAll()
            listensWaiting = 0
            isWorking = false
        }
    }

    // The server refused our refresh token: signed out on its side.
    private func serverSignedYouOut() {
        forgetAccount()
        errorText = GufyError.signedOut.message
    }

    private func forgetAccount() {
        defaults.removeObject(forKey: Self.usernameKey)
        username = nil
        addressInUse = nil
    }
}

// Holds the iOS background-time ticket so it is given back exactly once.
private final class BackgroundTicket: @unchecked Sendable {
    var id = UIBackgroundTaskIdentifier.invalid

    // iOS calls the expiry handler on the main thread and closes the app if the task is still open when
    // that handler returns, so on the main thread it is ended right away, not on a later turn.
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
