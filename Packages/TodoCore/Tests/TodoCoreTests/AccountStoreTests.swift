import Foundation
import Testing
// `@testable` reaches `AccountStore.usernameKey`, which is internal.
@testable import TodoCore

/// `@MainActor`, like `AccountStore`: the tests read and drive it where the
/// app does.
@MainActor
@Suite("Account store")
struct AccountStoreTests {
    static let personalTenant = IDTokenClaims.personalAccountTenantID
    static let username = "someone@example.com"

    /// An `AccountStore` wired to fakes: Microsoft's answers, the Keychain and
    /// the preferences. Nested types do not take the suite's actor: this one
    /// says it again.
    @MainActor
    struct Harness {
        let http: FakeHTTPClient
        let store: TestTokenStore
        let temporaryDefaults = TemporaryDefaults()
        let localData = LocalData()
        let account: AccountStore

        var defaults: UserDefaults { temporaryDefaults.defaults }

        /// - Parameters:
        ///   - answers: what the token endpoint answers, in order.
        ///   - store: empty unless the test gives its own.
        ///   - rememberedUsername: a username left by an earlier launch.
        init(_ answers: [HTTPResponse] = [], store: TestTokenStore = TestTokenStore(refreshToken: nil), rememberedUsername: String? = nil) {
            http = FakeHTTPClient(answers: answers)
            self.store = store
            let defaults = temporaryDefaults.defaults
            defaults.set(rememberedUsername, forKey: AccountStore.usernameKey)
            let client = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let tokens = AccessTokenProvider(client: client, store: store)
            let localData = localData
            account = AccountStore(client: client, tokens: tokens, store: store, defaults: defaults) {
                localData.forgotten += 1
            }
        }

        var rememberedUsername: String? {
            defaults.string(forKey: AccountStore.usernameKey)
        }
    }

    // MARK: Launch

    @Test("The first answer comes from the remembered username")
    func firstAnswer() {
        let remembered = Harness(rememberedUsername: Self.username).account
        #expect(remembered.state == .signedIn(username: Self.username))
        #expect(remembered.isSignedIn)
        let signedOut = Harness().account
        #expect(signedOut.state == .signedOut)
        #expect(!signedOut.isSignedIn)
    }

    @Test("At launch, a refresh token in the Keychain means signed in")
    func launchSignedIn() async {
        let remembered = Harness(store: TestTokenStore(), rememberedUsername: Self.username)
        await remembered.account.loadSavedAccount()
        #expect(remembered.account.state == .signedIn(username: Self.username))

        // A token without a remembered name.
        let unnamed = Harness(store: TestTokenStore())
        await unnamed.account.loadSavedAccount()
        #expect(unnamed.account.state == .signedIn(username: nil))

        // The account's tasks stay for the panel.
        #expect(remembered.localData.forgotten == 0 && unnamed.localData.forgotten == 0)
    }

    @Test("At launch, no refresh token means signed out, and the username is forgotten")
    func launchSignedOut() async {
        let harness = Harness(rememberedUsername: Self.username)
        await harness.account.loadSavedAccount()
        #expect(harness.account.state == .signedOut)
        #expect(harness.rememberedUsername == nil)
        // A snapshot left behind belongs to no one now.
        #expect(harness.localData.forgotten == 1)
    }

    @Test("At launch, a Keychain that cannot be read changes nothing")
    func launchKeychainError() async {
        let harness = Harness(store: TestTokenStore(failing: .load), rememberedUsername: Self.username)
        await harness.account.loadSavedAccount()
        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.rememberedUsername == Self.username)
        #expect(harness.localData.forgotten == 0)
    }

    // MARK: Signing in

    @Test("Signing in opens Microsoft's page, redeems the code, stores the token and names the account")
    func signIn() async throws {
        let harness = Harness([try tokenAnswer(idToken: fakeIDToken(tenant: Self.personalTenant, username: Self.username))])
        let page = SignInPage()

        await harness.account.signIn(using: page.approve)

        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.account.problem == nil)
        #expect(harness.rememberedUsername == Self.username)
        #expect(await harness.store.saved == ["fake-refresh-token-2"])

        // The page was Microsoft's, waiting for the app's own scheme.
        let opened = try #require(page.opened.first)
        #expect(opened.url.host() == "login.microsoftonline.com")
        #expect(opened.callbackScheme == "com.remibrenaut.todomenubar")
        // The code went to the token endpoint.
        let request = try #require(await harness.http.requests.first)
        #expect(try formFields(body(of: request))["code"] == "fake-code")
    }

    @Test("Closing the page or declining on it leaves the app signed out, with nothing to report", arguments: [
        SignInPage.Answer.close, .decline,
    ])
    func signInAbandoned(answer: SignInPage.Answer) async {
        let harness = Harness()
        let page = SignInPage(answer: answer)

        await harness.account.signIn(using: page.approve)

        #expect(harness.account.state == .signedOut)
        #expect(harness.account.problem == nil)
        #expect(await harness.http.requests.isEmpty)
        #expect(!harness.account.isSignedIn)
    }

    @Test("A failed sign-in leaves the app signed out, stores nothing and says why", arguments: [
        (Outcome.otherTenant, AccountStore.Problem.notPersonalAccount),
        (.offline, .offline),
        (.refused, .signInFailed),
    ])
    func signInFails(outcome: Outcome, expected: AccountStore.Problem) async throws {
        let harness = Harness(try outcome.answers())

        await harness.account.signIn(using: SignInPage().approve)

        #expect(harness.account.state == .signedOut)
        #expect(harness.account.problem == expected)
        #expect(await harness.store.saved.isEmpty)
        #expect(harness.rememberedUsername == nil)
    }

    @Test("A new attempt clears the problem of the last one")
    func retry() async throws {
        let harness = Harness([try tokenAnswer(idToken: fakeIDToken(tenant: Self.personalTenant, username: Self.username))])
        let page = SignInPage()
        await harness.account.signIn(using: SignInPage(answer: .fail(SheetFailure())).approve)
        #expect(harness.account.problem == .signInFailed)

        await harness.account.signIn(using: page.approve)

        #expect(harness.account.problem == nil)
        #expect(harness.account.state == .signedIn(username: Self.username))
    }

    // MARK: Signing in again (step 4.5)

    @Test("Signing in again as the same account replaces the token and keeps the account's tasks and changes; the engine stops while the page is open")
    func signInAgain() async throws {
        let harness = Harness(
            [try tokenAnswer(idToken: fakeIDToken(tenant: Self.personalTenant, username: Self.username))],
            store: TestTokenStore(),
            rememberedUsername: Self.username
        )
        let account = harness.account
        var stateDuringPage: AccountStore.State?

        await account.signIn { url, scheme in
            stateDuringPage = account.state
            return try await SignInPage().approve(url: url, callbackScheme: scheme)
        }

        #expect(stateDuringPage == .signingIn)
        #expect(account.state == .signedIn(username: Self.username))
        #expect(account.problem == nil)
        #expect(await harness.store.current == "fake-refresh-token-2")
        #expect(harness.localData.forgotten == 0)
    }

    @Test("Signing in again as another account, or after one the app could not name, forgets the first one's tasks and changes", arguments: [
        "someone-else@example.com" as String?, nil,
    ])
    func signInAgainOtherAccount(remembered: String?) async throws {
        let harness = Harness(
            [try tokenAnswer(idToken: fakeIDToken(tenant: Self.personalTenant, username: Self.username))],
            store: TestTokenStore(),
            rememberedUsername: remembered
        )
        await harness.account.loadSavedAccount()

        await harness.account.signIn(using: SignInPage().approve)

        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.rememberedUsername == Self.username)
        #expect(harness.localData.forgotten == 1)
    }

    @Test("Signing in again that fails, or that the person abandons, leaves the account signed in as it was", arguments: [
        Outcome.otherTenant, .offline, .refused,
    ])
    func signInAgainFails(outcome: Outcome) async throws {
        let harness = Harness(try outcome.answers(), store: TestTokenStore(), rememberedUsername: Self.username)

        await harness.account.signIn(using: SignInPage().approve)

        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.account.problem != nil)
        #expect(await harness.store.current == "fake-refresh-token-1")
        #expect(harness.rememberedUsername == Self.username)
        #expect(harness.localData.forgotten == 0)

        await harness.account.signIn(using: SignInPage(answer: .close).approve)
        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.account.problem == nil)
    }

    // MARK: Signing out

    @Test("Signing out forgets the refresh token, the username and the local data")
    func signOut() async {
        let harness = Harness(store: TestTokenStore(), rememberedUsername: Self.username)

        await harness.account.signOut()

        #expect(harness.account.state == .signedOut)
        #expect(await harness.store.current == nil)
        #expect(harness.rememberedUsername == nil)
        #expect(harness.localData.forgotten == 1)
    }

    @Test("If the refresh token cannot be deleted, the app stays signed in and says so")
    func signOutFails() async {
        let harness = Harness(store: TestTokenStore(failing: .delete), rememberedUsername: Self.username)

        await harness.account.signOut()

        #expect(harness.account.state == .signedIn(username: Self.username))
        #expect(harness.account.problem == .signOutFailed)
        #expect(harness.rememberedUsername == Self.username)
        #expect(harness.localData.forgotten == 0)
    }
}

/// Counts the calls of `AccountStore`'s `forgetLocalData`.
@MainActor
final class LocalData {
    var forgotten = 0
}

// MARK: - Helpers

/// Plays Microsoft's sign-in page: records how it was opened, and answers
/// like the page would.
@MainActor
final class SignInPage {
    enum Answer: Sendable, CustomTestStringConvertible {
        /// The person signs in: a redirect with a code and the attempt's state.
        case approve
        /// The person declines: a redirect with `error=access_denied`.
        case decline
        /// The person closes the sheet.
        case close
        /// The sheet fails with this error.
        case fail(any Error)

        var testDescription: String {
            switch self {
            case .approve: "approve"
            case .decline: "decline"
            case .close: "close"
            case .fail(let error): "fail with \(error)"
            }
        }
    }

    private let answer: Answer
    private(set) var opened: [(url: URL, callbackScheme: String)] = []

    init(answer: Answer = .approve) {
        self.answer = answer
    }

    /// The function `AccountStore.signIn(using:)` takes.
    func approve(url: URL, callbackScheme: String) async throws -> URL {
        opened.append((url, callbackScheme))
        let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "state" }?.value ?? ""
        let query: String
        switch answer {
        case .approve: query = "code=fake-code&state=\(state)"
        case .decline: query = "error=access_denied&state=\(state)"
        case .close: throw CancellationError()
        case .fail(let error): throw error
        }
        guard let redirect = URL(string: "\(callbackScheme)://auth?\(query)") else { throw URLError(.badURL) }
        return redirect
    }
}

/// The sign-in sheet could not be shown, for instance.
struct SheetFailure: Error {}

/// How the token endpoint answers a sign-in that goes wrong.
enum Outcome: Sendable, CaseIterable {
    /// A work or school account: `redeem` refuses its tenant.
    case otherTenant
    /// No answer at all.
    case offline
    /// Microsoft refuses the request.
    case refused

    func answers() throws -> [HTTPResponse] {
        switch self {
        case .otherTenant: [try tokenAnswer(idToken: fakeIDToken(tenant: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))]
        case .offline: []
        case .refused: [try .json(400, ["error": "invalid_client"])]
        }
    }
}
