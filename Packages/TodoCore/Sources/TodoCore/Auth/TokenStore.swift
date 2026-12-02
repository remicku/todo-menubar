import Foundation

/// Where the refresh token is kept between launches (PLAN.md §4.3).
///
/// The store holds one value: the refresh token of the signed-in account.
/// Access tokens are never stored: they live in memory, in
/// `AccessTokenProvider` (step 2.3). The app uses `KeychainTokenStore`;
/// tests and previews use `InMemoryTokenStore`.
///
/// The methods are `async` because the Keychain can make its caller wait for
/// a password dialog: an implementation can then do its work away from the
/// caller's actor (see `KeychainTokenStore`).
public protocol TokenStore: Sendable {
    /// The stored refresh token, or `nil` when there is none: nobody has
    /// signed in yet, or the account signed out.
    func load() async throws -> String?

    /// Stores `refreshToken` in place of the previous one. Microsoft replaces
    /// the refresh token at each use (PLAN.md A3), so this runs after every
    /// refresh, before the new access token is used.
    func save(_ refreshToken: String) async throws

    /// Forgets the refresh token, as signing out does. Deleting from an empty
    /// store is not an error.
    func delete() async throws
}

/// A `TokenStore` that keeps the refresh token in memory, for tests and
/// previews. It forgets it when the process ends.
///
/// An actor, so that tasks running at the same time read and write the value
/// one at a time, without a lock.
public actor InMemoryTokenStore: TokenStore {
    private var refreshToken: String?

    public init(refreshToken: String? = nil) {
        self.refreshToken = refreshToken
    }

    public func load() -> String? {
        refreshToken
    }

    public func save(_ refreshToken: String) {
        self.refreshToken = refreshToken
    }

    public func delete() {
        refreshToken = nil
    }
}
