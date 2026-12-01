import AuthenticationServices
import UIKit

// Shows Plex's sign-in page inside the app (the same kind of sheet official apps use),
// instead of switching to Safari. Plex is not asked to send the page anywhere afterwards
// (that confused its login on phones), so the sheet stays open on Plex's "you can close
// this" page until the user taps Cancel/Done; then `onFinish` is called.
final class PlexAuthSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var anchor: ASPresentationAnchor?   // the window the sheet slides up over
    private var opened = 0                      // counts sheets, so an old one's ending is ignored

    var isShowing: Bool { session != nil }

    // Opens the page. Does nothing if the sheet is already showing.
    @MainActor
    // `label` says which page it is, for the log.
    func open(_ url: URL, label: String, onFinish: @escaping @MainActor (_ approvedPage: Bool) -> Void) {
        guard session == nil else {
            Log.shared.write("sign-in: \(label) page is already showing")
            return
        }
        guard let window = PlexAuthSheet.keyWindow() else {
            Log.shared.write("sign-in: no window to show the Plex page over")
            return
        }
        anchor = window
        opened += 1
        let number = opened
        let made = ASWebAuthenticationSession(url: url, callback: .customScheme(PlexClient.callbackScheme)) {
            [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self = self, self.opened == number else { return }
                self.session = nil
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    Log.shared.write("sign-in: \(label) page closed by the user")
                } else if let error = error {
                    let code = (error as NSError).code
                    Log.shared.write("sign-in: \(label) page ended with error \(code): \(error.localizedDescription)")
                } else {
                    Log.shared.write("sign-in: \(label) page closed itself (callback: \(callbackURL != nil ? "yes" : "no"))")
                }
                onFinish(callbackURL != nil)
            }
        }
        made.presentationContextProvider = self
        // Share cookies with Safari, so an existing plex.tv login can be reused.
        made.prefersEphemeralWebBrowserSession = false
        session = made
        if made.start() {
            Log.shared.write("sign-in: \(label) page opened in the app (\(url.host ?? "?"))")
        } else {
            session = nil
            Log.shared.write("sign-in: the \(label) page could not be opened")
        }
    }

    @MainActor
    func close() {
        if session != nil { Log.shared.write("sign-in: closing the Plex page from the app") }
        opened += 1   // its ending is no longer interesting
        session?.cancel()
        session = nil
    }

    // iOS asks which window to show the sheet over: the one found in `open`.
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return anchor ?? ASPresentationAnchor()
    }

    // The app's key window (or any of its windows).
    @MainActor
    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        return windows.first(where: { $0.isKeyWindow }) ?? windows.first
    }
}
