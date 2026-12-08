import Foundation
import Synchronization
import Testing
// `@testable` reaches `AccessTokenProvider.session`, which is internal.
@testable import TodoCore

@Suite("Access token provider")
struct AccessTokenProviderTests {
    /// The provider, wired to fakes: Microsoft's answers, the store, the clock.
    struct Harness {
        static let start = Date(timeIntervalSince1970: 1_800_000_000)

        let http: FakeHTTPClient
        let store: TestTokenStore
        let clock = TestClock(start)
        let provider: AccessTokenProvider

        /// - Parameters:
        ///   - answers: what the token endpoint answers, in order. Past the
        ///     last one, requests fail as if the Mac were offline.
        ///   - store: holds `fake-refresh-token-1` unless the test gives its own.
        init(_ answers: [HTTPResponse], store: TestTokenStore = TestTokenStore()) {
            http = FakeHTTPClient(answers: answers)
            self.store = store
            let clock = clock
            let client = OAuthClient(configuration: OAuthClientTests.configuration, http: http, now: { clock.now() })
            provider = AccessTokenProvider(client: client, store: store, now: { clock.now() })
        }

        /// The refresh tokens sent to Microsoft so far, in order.
        func refreshTokensSent() async throws -> [String?] {
            try await http.requests.map { try formFields(body(of: $0))["refresh_token"] }
        }
    }

    /// The two ways to ask for a token.
    enum Call: CaseIterable {
        case token, forceRefresh

        func run(_ provider: AccessTokenProvider, for resource: APIResource) async throws -> AccessToken {
            switch self {
            case .token: try await provider.token(for: resource)
            case .forceRefresh: try await provider.forceRefresh(resource)
            }
        }
    }

    // MARK: Sharing and order

    @Test("Ten callers at once cause one refresh", arguments: Call.allCases)
    func tenCallersOneRefresh(call: Call) async throws {
        let harness = Harness([try tokenAnswer(accessToken: "fake-access-token-1")])
        let (http, provider) = (harness.http, harness.provider)
        await http.hold()

        let tokens = try await withThrowingTaskGroup(of: AccessToken.self) { group in
            for _ in 0..<10 {
                group.addTask { try await call.run(provider, for: .graph) }
            }
            await http.waitForRequests(1)
            await letOtherTasksRun()
            await http.release()
            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(tokens.count == 10)
        #expect(tokens.allSatisfy { $0.value == "fake-access-token-1" })
        #expect(await http.requests.count == 1)
    }

    @Test("Refreshes run one at a time, and the second sends the refresh token the first stored")
    func refreshesInOrder() async throws {
        let harness = Harness([
            try tokenAnswer(refreshToken: "fake-refresh-token-2"),
            try tokenAnswer(refreshToken: "fake-refresh-token-3"),
        ])
        let (http, provider) = (harness.http, harness.provider)
        await http.hold()

        let graph = Task { try await provider.token(for: .graph) }
        await http.waitForRequests(1)
        let substrate = Task { try await provider.token(for: .substrate) }
        await letOtherTasksRun()
        // The Substrate refresh waits for the Graph one, which is held.
        #expect(await http.requests.count == 1)

        await http.release()
        _ = try await (graph.value, substrate.value)

        #expect(try await harness.refreshTokensSent() == ["fake-refresh-token-1", "fake-refresh-token-2"])
        #expect(await harness.store.current == "fake-refresh-token-3")
    }

    // MARK: Cache and expiry

    @Test("A token is reused until five minutes before it expires, then renewed")
    func expiry() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            try tokenAnswer(accessToken: "fake-access-token-2"),
        ])
        let provider = harness.provider

        let first = try await provider.token(for: .graph)
        #expect(first.expiresAt == Harness.start + 3599)

        harness.clock.set(first.expiresAt - 5 * 60 - 1)
        #expect(try await provider.token(for: .graph).value == "fake-access-token-1")
        #expect(await harness.http.requests.count == 1)

        harness.clock.set(first.expiresAt - 5 * 60)
        #expect(try await provider.token(for: .graph).value == "fake-access-token-2")
        #expect(await harness.http.requests.count == 2)
    }

    @Test("Each API has its own token")
    func oneTokenPerAPI() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            try tokenAnswer(accessToken: "fake-access-token-2"),
        ])
        let provider = harness.provider

        #expect(try await provider.token(for: .graph).value == "fake-access-token-1")
        #expect(try await provider.token(for: .substrate).value == "fake-access-token-2")
        // Both are kept.
        #expect(try await provider.token(for: .graph).value == "fake-access-token-1")
        #expect(try await provider.token(for: .substrate).value == "fake-access-token-2")

        let requests = await harness.http.requests
        #expect(try requests.map { try formFields(body(of: $0))["scope"] } == [
            "https://graph.microsoft.com/Tasks.ReadWrite offline_access",
            "https://outlook.office.com/Tasks.ReadWrite offline_access",
        ])
    }

    @Test("forceRefresh replaces a token that has not expired")
    func forceRefresh() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            try tokenAnswer(accessToken: "fake-access-token-2"),
        ])
        let provider = harness.provider

        #expect(try await provider.token(for: .graph).value == "fake-access-token-1")
        #expect(try await provider.forceRefresh(.graph).value == "fake-access-token-2")
        #expect(try await provider.token(for: .graph).value == "fake-access-token-2")
        #expect(await harness.http.requests.count == 2)
    }

    // MARK: Rotation

    @Test("The new refresh token is stored before the access token is returned")
    func rotationIsStored() async throws {
        let harness = Harness([try tokenAnswer(refreshToken: "fake-refresh-token-2")])
        _ = try await harness.provider.token(for: .graph)
        #expect(await harness.store.current == "fake-refresh-token-2")
    }

    @Test("Without a new refresh token in the answer, the old one stays")
    func noRotation() async throws {
        let harness = Harness([try tokenAnswer(refreshToken: nil), try tokenAnswer(refreshToken: nil)])
        _ = try await harness.provider.token(for: .graph)
        _ = try await harness.provider.token(for: .substrate)
        #expect(await harness.store.current == "fake-refresh-token-1")
        #expect(try await harness.refreshTokensSent() == ["fake-refresh-token-1", "fake-refresh-token-1"])
    }

    @Test("If the new refresh token cannot be stored, the call fails and keeps nothing")
    func storeFailure() async throws {
        let harness = Harness([try tokenAnswer(), try tokenAnswer()], store: TestTokenStore(failing: .save))

        await #expect(throws: StoreFailure.self) { try await harness.provider.token(for: .graph) }
        // The access token was not kept: the next call asks again.
        await #expect(throws: StoreFailure.self) { try await harness.provider.token(for: .graph) }
        #expect(await harness.http.requests.count == 2)
    }

    // MARK: Failures

    @Test("A refused refresh token surfaces as reauthenticationRequired, and no old token is handed out", arguments: Call.allCases)
    func refusedRefreshToken(call: Call) async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1", refreshToken: "fake-refresh-token-2"),
            try .json(400, ["error": "invalid_grant"]),
            try .json(400, ["error": "invalid_grant"]),
        ])
        let provider = harness.provider
        let first = try await provider.token(for: .graph)

        // A refresh starts either because the token expired, or because the
        // API refused it (forceRefresh, while it is still valid).
        if call == .token {
            harness.clock.set(first.expiresAt)
        }
        await #expect(throws: OAuthError.reauthenticationRequired) { try await call.run(provider, for: .graph) }

        // The failure is not remembered, and the old token does not come back:
        // the next call asks Microsoft again.
        await #expect(throws: OAuthError.reauthenticationRequired) { try await provider.token(for: .graph) }
        #expect(await harness.http.requests.count == 3)
        // The refresh token stays: only a sign-in replaces it, and only a
        // sign-out deletes it. A consent error can concern one API only
        // (PLAN.md §4.4 then falls back to Graph).
        #expect(await harness.store.current == "fake-refresh-token-2")
    }

    @Test("A refresh token refused for one API forgets the tokens of every API: the other's next request asks Microsoft too")
    func refusedForOneForgetsAll() async throws {
        // Access revoked (step 6.6). Graph's token, minted before, would
        // serve for up to an hour more, and the account would look like My
        // Day alone refused: tasks by due date instead of "Sign-in required".
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            try tokenAnswer(accessToken: "fake-access-token-2"),
            try .json(400, ["error": "invalid_grant"]),
            try .json(400, ["error": "invalid_grant"]),
        ])
        let provider = harness.provider
        _ = try await provider.token(for: .graph)
        _ = try await provider.token(for: .substrate)

        await #expect(throws: OAuthError.reauthenticationRequired) { try await provider.forceRefresh(.substrate) }

        // Graph's token has not expired, and is not handed out.
        await #expect(throws: OAuthError.reauthenticationRequired) { try await provider.token(for: .graph) }
        #expect(await harness.http.requests.count == 4)
    }

    @Test("Refused for one API alone (a consent), the refresh token still serves the other")
    func refusedForOneOtherWorks() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1", refreshToken: "fake-refresh-token-2"),
            try .json(400, ["error": "consent_required"]),
            try tokenAnswer(accessToken: "fake-access-token-3", refreshToken: "fake-refresh-token-3"),
        ])
        let provider = harness.provider
        _ = try await provider.token(for: .graph)

        await #expect(throws: OAuthError.reauthenticationRequired) { try await provider.token(for: .substrate) }

        // One request more, and Graph works on.
        #expect(try await provider.token(for: .graph).value == "fake-access-token-3")
        #expect(await harness.store.current == "fake-refresh-token-3")
    }

    @Test("A network failure of one API's refresh keeps the token of the other")
    func offlineForOneKeepsOther() async throws {
        let harness = Harness([try tokenAnswer(accessToken: "fake-access-token-1")])
        let provider = harness.provider
        _ = try await provider.token(for: .graph)

        await #expect(throws: URLError.self) { try await provider.token(for: .substrate) }

        #expect(try await provider.token(for: .graph).value == "fake-access-token-1")
        #expect(await harness.http.requests.count == 2)
    }

    @Test("A network failure comes through, and the next call tries again")
    func offline() async throws {
        let harness = Harness([])  // no answer: every request fails with URLError

        await #expect(throws: URLError.self) { try await harness.provider.token(for: .graph) }
        await #expect(throws: URLError.self) { try await harness.provider.token(for: .graph) }
        #expect(await harness.http.requests.count == 2)
        #expect(await harness.store.current == "fake-refresh-token-1")
    }

    // MARK: Signing in

    @Test("Signing in stores the refresh token and keeps the access token")
    func signIn() async throws {
        let harness = Harness([], store: TestTokenStore(refreshToken: nil))

        try await harness.provider.signIn(with: newSignIn())

        #expect(await harness.store.saved == ["fake-refresh-token-9"])
        #expect(try await harness.provider.token(for: .graph).value == "fake-access-token-9")
        #expect(await harness.http.requests.isEmpty)
    }

    @Test("Signing in forgets the tokens of the previous session")
    func signInReplacesSession() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            try tokenAnswer(accessToken: "fake-access-token-2"),
        ])
        let provider = harness.provider
        #expect(try await provider.token(for: .substrate).value == "fake-access-token-1")

        try await provider.signIn(with: newSignIn())

        // The Substrate token of the previous account is not handed out: a
        // new one is minted from the new refresh token.
        #expect(try await provider.token(for: .substrate).value == "fake-access-token-2")
        #expect(try await harness.refreshTokensSent() == ["fake-refresh-token-1", "fake-refresh-token-9"])
    }

    @Test("A refresh of the previous session that comes back after a sign-in is dropped")
    func signInDuringRefresh() async throws {
        let harness = Harness([try tokenAnswer(refreshToken: "fake-refresh-token-2")])
        let (http, provider) = (harness.http, harness.provider)
        await http.hold()

        let previous = Task { try await provider.token(for: .substrate) }
        await http.waitForRequests(1)
        let signIn = Task { try await provider.signIn(with: newSignIn()) }
        while await provider.session == 0 {
            await Task.yield()
        }
        await http.release()

        await #expect(throws: CancellationError.self) { try await previous.value }
        try await signIn.value
        // Only the new session's refresh token was ever written.
        #expect(await harness.store.saved == ["fake-refresh-token-9"])
        #expect(try await provider.token(for: .graph).value == "fake-access-token-9")
    }

    @Test("If the refresh token of a sign-in cannot be stored, its access token is not kept")
    func signInStoreFailure() async throws {
        let harness = Harness([], store: TestTokenStore(failing: .save))

        await #expect(throws: StoreFailure.self) { try await harness.provider.signIn(with: newSignIn()) }
        // The next call asks Microsoft (and finds no network) instead of
        // handing out the sign-in's access token.
        await #expect(throws: URLError.self) { try await harness.provider.token(for: .graph) }
    }

    // MARK: Signed out

    @Test("With no refresh token stored, nothing is sent")
    func notSignedIn() async throws {
        let harness = Harness([], store: TestTokenStore(refreshToken: nil))
        await #expect(throws: OAuthError.notSignedIn) { try await harness.provider.token(for: .graph) }
        #expect(await harness.http.requests.isEmpty)
    }

    @Test("Signing out deletes the refresh token and forgets the access tokens")
    func signOut() async throws {
        let harness = Harness([try tokenAnswer()])
        _ = try await harness.provider.token(for: .graph)

        try await harness.provider.signOut()

        #expect(await harness.store.current == nil)
        await #expect(throws: OAuthError.notSignedIn) { try await harness.provider.token(for: .graph) }
        #expect(await harness.http.requests.count == 1)
    }

    @Test("Refreshes under way or waiting when the account signs out are dropped")
    func signOutDuringRefresh() async throws {
        let harness = Harness([try tokenAnswer(refreshToken: "fake-refresh-token-2"), try tokenAnswer()])
        let (http, provider) = (harness.http, harness.provider)
        await http.hold()

        let graph = Task { try await provider.token(for: .graph) }
        await http.waitForRequests(1)
        let substrate = Task { try await provider.token(for: .substrate) }  // waits for the Graph refresh
        await letOtherTasksRun()
        let signOut = Task { try await provider.signOut() }
        // The sign-out forgets everything at once, then waits for the refreshes before deleting.
        while await provider.session == 0 {
            await Task.yield()
        }
        await http.release()

        await #expect(throws: CancellationError.self) { try await graph.value }
        await #expect(throws: CancellationError.self) { try await substrate.value }
        try await signOut.value
        // The Graph answer's refresh token was never written, not even before
        // the deletion, and the Substrate refresh never left.
        #expect(await harness.store.saved.isEmpty)
        #expect(await harness.store.current == nil)
        #expect(await http.requests.count == 1)
        await #expect(throws: OAuthError.notSignedIn) { try await provider.token(for: .graph) }
    }
}

// MARK: - Helpers

/// What a sign-in of another account returns: a Graph token and a refresh
/// token that the store does not hold yet.
private func newSignIn() -> SignIn {
    SignIn(
        accessToken: AccessToken(
            value: "fake-access-token-9",
            resource: .graph,
            expiresAt: AccessTokenProviderTests.Harness.start + 3599
        ),
        refreshToken: "fake-refresh-token-9",
        account: IDTokenClaims(tenantID: IDTokenClaims.personalAccountTenantID, username: "someone@example.com")
    )
}

/// Lets the tasks a test started reach the provider, by giving way to them a
/// number of times. Not a sleep: no time passes. When a test needs certainty,
/// it waits for a state instead (`waitForRequests`, `session`).
func letOtherTasksRun() async {
    for _ in 0..<100 {
        await Task.yield()
    }
}

/// A clock that stands still until the test moves it.
///
/// `now` is a plain synchronous function, so the date lives behind a `Mutex`,
/// which makes the class safe to share between tasks without an actor.
final class TestClock: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date) {
        self.date = Mutex(date)
    }

    func now() -> Date {
        date.withLock { $0 }
    }

    func set(_ newDate: Date) {
        date.withLock { $0 = newDate }
    }
}
