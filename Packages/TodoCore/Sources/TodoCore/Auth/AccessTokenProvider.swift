import Foundation
import os

/// Hands out access tokens, one per API, and keeps the refresh token current
/// (PLAN.md §4.3).
///
/// Every request to Graph or Substrate starts with `token(for:)`. The provider
/// keeps the last access token of each API in memory and returns it while it
/// has more than five minutes left. Otherwise it mints a new one from the
/// refresh token in the `TokenStore`, and stores the refresh token that
/// Microsoft sends back in place of the old one before it returns.
///
/// An actor, because many tasks ask for tokens at once (the sync engine, the
/// due-today sweep, a write) and the refresh token must change hands in order:
///
/// - **Callers that want the same API while its refresh is under way wait for
///   that refresh** instead of sending their own. Ten callers, one request.
/// - **Refreshes run one at a time, whatever the API.** Each one sends the
///   refresh token and gets a new one back (A3). Two at the same moment would
///   both send the same token, and whichever finished last would decide which
///   new token stays in the store. In a row, the second reads what the first
///   saved.
/// - **Signing in and out wait their turn too**, so a refresh that was
///   already out can never write its new refresh token after the item was
///   deleted, or over the token of a new sign-in.
///
/// Errors pass through as they come: `OAuthError` from the token endpoint,
/// `URLError` when there is no network (the app is offline, not signed out),
/// the store's own error when the Keychain fails. Only `OAuthError.notSignedIn`
/// is the provider's own.
public actor AccessTokenProvider {
    /// A token this close to its expiry is renewed instead of being used, so
    /// that a request never leaves with a token that expires on the way, or
    /// while a slow request waits for its answer.
    public static let expiryMargin: TimeInterval = 5 * 60

    private let client: OAuthClient
    private let store: any TokenStore
    private let now: @Sendable () -> Date

    /// The last access token of each API, in memory only (§4.3).
    private var cache: [APIResource: AccessToken] = [:]
    /// The refresh under way, or waiting its turn, for each API: a caller that
    /// wants the same API joins it.
    private var refreshes: [APIResource: Task<AccessToken, any Error>] = [:]
    /// Waits until the last operation on the store has finished. Each new
    /// operation (a refresh, a sign-in, a sign-out) starts by calling it, so
    /// they run in the order they were asked for, one at a time. See `enqueue`.
    private var waitForQueue: (@Sendable () async -> Void)?
    /// The subsystem is the app's bundle identifier (decision 22). Lines
    /// name an API, never a token.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "AccessTokenProvider"
    )

    /// Goes up by one at each sign-in and sign-out. A refresh remembers the
    /// number it started with: if it has changed when the answer comes back,
    /// the answer belongs to a session that is over, and it is dropped. Not
    /// private, so that a test can wait for a sign-out to have begun.
    private(set) var session = 0

    /// - Parameters:
    ///   - client: mints access tokens from the refresh token.
    ///   - store: holds the refresh token: the Keychain in the app, memory in tests.
    ///   - now: the clock that decides whether a token is still fresh. Tests
    ///     pass one they can move forward. Give `client` the same clock: it
    ///     dates the expiry of the tokens it mints.
    public init(client: OAuthClient, store: any TokenStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.store = store
        self.now = now
    }

    /// An access token for `resource` with at least five minutes left.
    ///
    /// - Throws: `OAuthError.notSignedIn` when the store holds no refresh token;
    ///   `OAuthError.reauthenticationRequired` when Microsoft no longer accepts
    ///   it; `CancellationError` when the account signed out while the refresh
    ///   was under way; or whatever the network or the store threw.
    public func token(for resource: APIResource) async throws -> AccessToken {
        if let token = cache[resource], now() < token.expiresAt.addingTimeInterval(-Self.expiryMargin) {
            return token
        }
        return try await refresh(resource)
    }

    /// A new access token for `resource`, even if the one in memory has not
    /// expired: for when the API answered 401 to it (§4.6, step 3.2).
    ///
    /// When a refresh of `resource` is already under way, its token is the
    /// answer: it is newer than the one that was refused.
    ///
    /// - Throws: the same errors as `token(for:)`.
    public func forceRefresh(_ resource: APIResource) async throws -> AccessToken {
        try await refresh(resource)
    }

    /// Starts a new session with the tokens of a sign-in: stores its refresh
    /// token, and keeps its access token.
    ///
    /// The tokens of the previous session are forgotten at once: they may
    /// belong to another account. The refresh token is stored through the
    /// queue, after any refresh still under way, so that such a refresh can
    /// never write the previous session's token over this one: the provider
    /// is the only writer of the store.
    ///
    /// - Throws: the store's error if the refresh token could not be stored;
    ///   `CancellationError` if the account signed out meanwhile.
    public func signIn(with signIn: SignIn) async throws {
        session += 1
        cache = [:]
        refreshes = [:]
        let session = self.session
        try await enqueue { try await self.store.save(signIn.refreshToken) }.value
        guard session == self.session else { throw CancellationError() }
        // Kept only once the refresh token is stored: the app is not signed
        // in until then.
        cache[signIn.accessToken.resource] = signIn.accessToken
    }

    /// Forgets every access token and deletes the refresh token from the store.
    ///
    /// The provider forgets its tokens at once: from here on it hands out none
    /// that it had before. The deletion waits until a refresh already under way
    /// has finished, so that refresh cannot store its new refresh token after
    /// the deletion; its own callers get a `CancellationError`.
    ///
    /// - Throws: the store's error if the refresh token could not be deleted.
    public func signOut() async throws {
        session += 1
        cache = [:]
        // The refreshes under way still finish, and drop their answer. A caller
        // from now on starts a new one, which finds the store empty.
        refreshes = [:]
        try await enqueue { try await self.store.delete() }.value
    }

    // MARK: Refresh

    /// Joins the refresh of `resource` under way, or starts one.
    private func refresh(_ resource: APIResource) async throws -> AccessToken {
        if let running = refreshes[resource] {
            return try await running.value
        }
        // The token in memory is no longer one to hand out: it is about to
        // expire, or the API refused it. If the refresh fails, nothing is left
        // that a later call could return by mistake.
        cache[resource] = nil
        let session = self.session
        let refresh = enqueue { try await self.performRefresh(resource, session: session) }
        refreshes[resource] = refresh
        let result = await refresh.result
        // A sign-out may have replaced the table, or another refresh may stand
        // there by now: remove only this one.
        if refreshes[resource] == refresh {
            refreshes[resource] = nil
        }
        return try result.get()
    }

    /// One refresh, when its turn in the queue comes.
    private func performRefresh(_ resource: APIResource, session: Int) async throws -> AccessToken {
        // The checks of `session` stand after each `await`: while this method
        // waits, the actor runs other calls, and one of them may be a sign-out.
        guard session == self.session else { throw CancellationError() }
        guard let refreshToken = try await store.load() else { throw OAuthError.notSignedIn }

        let grant: TokenGrant
        do {
            grant = try await client.refresh(refreshToken: refreshToken, for: resource)
        } catch OAuthError.reauthenticationRequired {
            // Microsoft no longer accepts the refresh token for this API:
            // access revoked, a password changed, or a consent missing for
            // this API alone. The access tokens of the other APIs, minted
            // before, may outlive it by up to an hour, and would hide which
            // (step 6.6): a revoked account would look like My Day alone
            // refused, and the panel would list tasks by due date instead
            // of asking for a sign-in. Forgotten, the next request of any API
            // asks Microsoft, which answers for that API too.
            if session == self.session {
                cache = [:]
            }
            Self.logger.notice("refresh token refused for \(String(describing: resource), privacy: .public): the access tokens of every API forgotten")
            throw OAuthError.reauthenticationRequired
        }
        guard session == self.session else { throw CancellationError() }

        // Microsoft replaces the refresh token at each use (A3). Store the new
        // one before the access token is used: if the app quit right after,
        // the next launch would otherwise start from a token Microsoft expects
        // to be thrown away. With no new one in the answer, the old one stays.
        if let rotated = grant.refreshToken {
            try await store.save(rotated)
        }
        guard session == self.session else { throw CancellationError() }

        cache[resource] = grant.accessToken
        return grant.accessToken
    }

    // MARK: Queue

    /// Starts `operation` once every operation queued before it has finished,
    /// whether it succeeded or not.
    ///
    /// The queue is a chain of tasks: each one first waits for the one before
    /// it. It needs no lock, because only the actor reads and replaces
    /// `waitForQueue`, and nothing in it waits for a later operation, so the
    /// chain cannot deadlock.
    private func enqueue<Value: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Value
    ) -> Task<Value, any Error> {
        let previous = waitForQueue
        let task = Task {
            await previous?()
            return try await operation()
        }
        waitForQueue = { _ = await task.result }
        return task
    }
}
