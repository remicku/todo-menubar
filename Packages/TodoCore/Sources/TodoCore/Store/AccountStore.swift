import Foundation
import Observation

/// Who is signed in, and the two actions that change it (PLAN.md §4.3).
///
/// The settings window and the panel read `state` and `problem`; SwiftUI
/// redraws them when either changes, because the class is `@Observable`.
/// `@MainActor`: the views read it on the main thread, and every change
/// happens there too.
///
/// Signing in runs the three legs of `OAuthClient` and hands the result to
/// `AccessTokenProvider`, which stores the refresh token. This type never
/// writes the token itself, and keeps no token.
@MainActor
@Observable
public final class AccountStore {
    public enum State: Equatable, Sendable {
        case signedOut
        /// The sign-in sheet is open, or the code is being redeemed.
        case signingIn
        /// `username` is the address (or phone number) the person signs in
        /// with, `nil` if Microsoft did not send one.
        case signedIn(username: String?)
    }

    /// What went wrong with the last action, for the settings to say. Not a
    /// sentence: `TodoCore` holds no user-visible text (decision 18).
    public enum Problem: Equatable, Sendable {
        /// Microsoft could not be reached: no network, a timeout, a TLS failure.
        case offline
        /// The account is not a personal Microsoft account (§4.3, guard 4).
        case notPersonalAccount
        case signInFailed
        /// The refresh token could not be deleted: the app stays signed in.
        case signOutFailed
    }

    /// Shows Microsoft's sign-in page at `url` and returns the redirect it
    /// ends on, a URL whose scheme is `callbackScheme`. Throws
    /// `CancellationError` when the person closes the page. The app passes
    /// SwiftUI's `WebAuthenticationSession`; tests pass a function that
    /// answers at once.
    public typealias WebAuthentication = @MainActor (_ url: URL, _ callbackScheme: String) async throws -> URL

    public private(set) var state: State
    public private(set) var problem: Problem?

    private let client: OAuthClient
    private let tokens: AccessTokenProvider
    private let store: any TokenStore
    private let defaults: UserDefaults

    /// The `UserDefaults` key of the signed-in account's username.
    ///
    /// The Keychain holds the refresh token only (§4.3), and the username
    /// comes from the ID token of the sign-in, which is not kept. So the app
    /// remembers the name it shows here, next to its other preferences. It
    /// is not a secret, and it leaves with Sign Out.
    static let usernameKey = "signedInUsername"

    /// - Parameter defaults: where the username is remembered. Tests pass a
    ///   suite of their own.
    public init(client: OAuthClient, tokens: AccessTokenProvider, store: any TokenStore, defaults: UserDefaults = .standard) {
        self.client = client
        self.tokens = tokens
        self.store = store
        self.defaults = defaults
        // A first answer without waiting for the Keychain: a username is
        // remembered exactly while someone is signed in. `loadSavedAccount()`
        // checks it against the Keychain.
        state = defaults.string(forKey: Self.usernameKey).map { .signedIn(username: $0) } ?? .signedOut
    }

    /// At launch: signed in if the Keychain holds a refresh token.
    ///
    /// If the Keychain cannot be read, the first answer stays: a passing
    /// Keychain error should not look like a sign-out.
    public func loadSavedAccount() async {
        let refreshToken: String?
        do {
            refreshToken = try await store.load()
        } catch {
            return
        }
        // A sign-in may have started while the Keychain was read.
        guard state != .signingIn else { return }
        if refreshToken == nil {
            defaults.removeObject(forKey: Self.usernameKey)
            state = .signedOut
        } else if state == .signedOut {
            // A token without a remembered username: still signed in.
            state = .signedIn(username: nil)
        }
    }

    /// Runs the whole sign-in: Microsoft's page, the redirect, the code, the
    /// tokens. Does nothing unless signed out.
    ///
    /// Closing the page, or declining on it, leaves the app signed out with
    /// no problem to show: the person chose to.
    public func signIn(using authenticate: WebAuthentication) async {
        guard state == .signedOut else { return }
        state = .signingIn
        problem = nil
        do {
            // A fresh verifier and state for each attempt, forgotten after it.
            let attempt = PKCE()
            let redirect = try await authenticate(client.authorizationURL(for: attempt), client.configuration.redirectScheme)
            let code = try client.authorizationCode(from: redirect, for: attempt)
            // `redeem` refuses any account but a personal one.
            let signIn = try await client.redeem(code: code, verifier: attempt.verifier)
            try await tokens.signIn(with: signIn)
            remember(username: signIn.account.username)
            state = .signedIn(username: signIn.account.username)
        } catch {
            state = .signedOut
            problem = Self.problem(signingInAfter: error)
        }
    }

    /// Forgets the account: the refresh token and the access tokens, and the
    /// username. The settings show "signed out" at once.
    public func signOut() async {
        guard case .signedIn(let username) = state else { return }
        state = .signedOut
        problem = nil
        remember(username: nil)
        do {
            try await tokens.signOut()
        } catch {
            // The refresh token is still in the Keychain, so the next launch
            // would find the account signed in: say so now. The provider has
            // forgotten its access tokens, but mints new ones from that token.
            remember(username: username)
            state = .signedIn(username: username)
            problem = .signOutFailed
        }
    }

    private func remember(username: String?) {
        if let username {
            defaults.set(username, forKey: Self.usernameKey)
        } else {
            defaults.removeObject(forKey: Self.usernameKey)
        }
    }

    /// What to tell the person after a failed sign-in. `nil` when they closed
    /// the page or declined on it: nothing to report.
    static func problem(signingInAfter error: any Error) -> Problem? {
        switch error {
        case is CancellationError, OAuthError.accessDenied:
            nil
        case OAuthError.notPersonalAccount:
            .notPersonalAccount
        case is URLError:
            .offline
        default:
            .signInFailed
        }
    }
}
