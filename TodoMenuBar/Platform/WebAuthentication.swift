import AuthenticationServices
import SwiftUI

extension WebAuthenticationSession {
    /// Shows Microsoft's sign-in page in a sheet and returns the redirect it
    /// ends on (PLAN.md §4.3). This is the `AccountStore.WebAuthentication`
    /// that the settings window passes to `signIn(using:)`.
    ///
    /// `WebAuthenticationSession` is SwiftUI's form of
    /// `ASWebAuthenticationSession`: a view reads it from its environment
    /// (`@Environment(\.webAuthenticationSession)`), and the sheet then opens
    /// over that view's window, with no window to look up by hand.
    ///
    /// - The browser session is *ephemeral*: the sheet shares no cookies with
    ///   the default browser, so it asks for the password each time and never
    ///   reuses a session that the browser holds for another account, such as
    ///   the school one (§4.3, guard 3). The default browser runs the sheet:
    ///   Chrome then opens a window without its extensions, so a password
    ///   manager that lives in one cannot fill the password (PLAN.md M21).
    ///   Kept knowing it: a sign-in is rare.
    /// - `.customScheme` closes the sheet as soon as Microsoft redirects to
    ///   `<bundle identifier>://auth`. The scheme needs no entry in
    ///   `Info.plist`: the session catches the redirect itself.
    ///
    /// - Throws: `CancellationError` when the person closes the sheet, the
    ///   error `AccountStore` takes as "nothing to report".
    func signInRedirect(url: URL, callbackScheme: String) async throws -> URL {
        do {
            return try await authenticate(
                using: url,
                callback: .customScheme(callbackScheme),
                preferredBrowserSession: .ephemeral,
                additionalHeaderFields: [:]
            )
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            throw CancellationError()
        }
    }
}
