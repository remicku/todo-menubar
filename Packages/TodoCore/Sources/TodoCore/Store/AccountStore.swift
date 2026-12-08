import Foundation
import Observation
import os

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

    /// Whether someone is signed in: the sync engine runs exactly then, and
    /// shows no snapshot otherwise (step 3.6).
    public var isSignedIn: Bool {
        if case .signedIn = state { true } else { false }
    }

    private let client: OAuthClient
    private let tokens: AccessTokenProvider
    private let store: any TokenStore
    private let defaults: UserDefaults
    /// Deletes what the app keeps of the account's data: the snapshot cache
    /// and the outbox (`TodayStore.forget()`).
    private let forgetLocalData: @MainActor () -> Void

    /// The subsystem is the app's bundle identifier (decision 22). Lines
    /// say what happened to the account, never its name or a token.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "AccountStore"
    )

    /// The `UserDefaults` key of the signed-in account's username.
    ///
    /// The Keychain holds the refresh token only (§4.3), and the username
    /// comes from the ID token of the sign-in, which is not kept. So the app
    /// remembers the name it shows here, next to its other preferences. It
    /// is not a secret, and it leaves with Sign Out.
    static let usernameKey = "signedInUsername"

    /// - Parameters:
    ///   - defaults: where the username is remembered. Tests pass a suite of
    ///     their own.
    ///   - forgetLocalData: deletes the account's data kept on this Mac. It
    ///     runs once the account is gone: after a sign-out, and at launch
    ///     when the Keychain holds no token. Local data then exists only
    ///     while someone is signed in, like the remembered username.
    public init(
        client: OAuthClient,
        tokens: AccessTokenProvider,
        store: any TokenStore,
        defaults: UserDefaults = .standard,
        forgetLocalData: @escaping @MainActor () -> Void = {}
    ) {
        self.client = client
        self.tokens = tokens
        self.store = store
        self.defaults = defaults
        self.forgetLocalData = forgetLocalData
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
            Self.logger.notice("no refresh token in the Keychain: signed out")
            defaults.removeObject(forKey: Self.usernameKey)
            // Left by a session whose token was deleted some other way.
            forgetLocalData()
            state = .signedOut
        } else if state == .signedOut {
            // A token without a remembered username: still signed in.
            state = .signedIn(username: nil)
        }
    }

    /// Runs the whole sign-in: Microsoft's page, the redirect, the code, the
    /// tokens. Does nothing while a sign-in runs.
    ///
    /// Closing the page, or declining on it, leaves the app as it was, with
    /// no problem to show: the person chose to.
    ///
    /// **Signed in already**, this is the sign-in Microsoft asks for when it
    /// no longer accepts the refresh token (the indicator's "Sign-in
    /// required", §4.6, step 4.5). The new token replaces the old one. The
    /// tasks and the changes not sent stay, so that a tick waiting for the
    /// sign-in goes through after it, if the account is the same one: the
    /// same username as before. Another one, or one whose name the app does
    /// not know, gets them forgotten, so that no change made for one
    /// account reaches another. A failure leaves the account signed in, as
    /// it was, with the problem.
    ///
    /// While the page is open the state is `signingIn`, so the sync engine
    /// stops (`isSignedIn`); it starts again after, and sends what waits.
    public func signIn(using authenticate: WebAuthentication) async {
        let previous: State = state
        guard previous != .signingIn else { return }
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
            if case .signedIn(let username) = previous, username == nil || username != signIn.account.username {
                // After the new token is stored: if it could not be, the
                // account and its data stay as they were.
                forgetLocalData()
                Self.logger.notice("signed in again, maybe another account: the tasks and the changes not sent forgotten")
            } else if case .signedIn = previous {
                Self.logger.notice("signed in again, same account: the changes not sent are kept")
            } else {
                Self.logger.notice("signed in")
            }
            remember(username: signIn.account.username)
            state = .signedIn(username: signIn.account.username)
        } catch {
            // Signed in before: still signed in, with the token it had.
            state = previous
            problem = Self.problem(signingInAfter: error)
            if problem != nil {
                Self.logger.error("sign-in failed: \(AccessCheck.summary(of: error), privacy: .public)")
            }
        }
    }

    /// Forgets the account: the refresh token and the access tokens, the
    /// username, and the data kept on this Mac. The settings show "signed
    /// out" at once.
    public func signOut() async {
        guard case .signedIn(let username) = state else { return }
        state = .signedOut
        problem = nil
        remember(username: nil)
        do {
            try await tokens.signOut()
            // After the token, not before: if it cannot be deleted, the
            // account stays, and so do its tasks.
            forgetLocalData()
            Self.logger.notice("signed out")
        } catch {
            // The refresh token is still in the Keychain, so the next launch
            // would find the account signed in: say so now. The provider has
            // forgotten its access tokens, but mints new ones from that token.
            Self.logger.error("sign-out failed: \(AccessCheck.summary(of: error), privacy: .public)")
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
