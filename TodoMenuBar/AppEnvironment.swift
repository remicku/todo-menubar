import Foundation
import TodoCore

/// Builds the app's long-lived objects from `TodoCore` once, at launch, and
/// wires them together (PLAN.md §4.1, §4.2).
///
/// Without a usable client ID (`AppConfig.oauth` is `nil`) nothing that talks
/// to Microsoft is built: the app shows "No client ID configured" and has no
/// way to send a request (§4.3).
@MainActor
final class AppEnvironment {
    /// Who is signed in. `nil` when no client ID is configured.
    let account: AccountStore?
    /// Proves that both tokens work (step 2.5). `nil` with `account`.
    let accessCheck: AccessCheck?
    /// Reads today's tasks: My Day, plus the tasks due today (§4.4). `nil`
    /// with `account`. Nothing asks it yet: the sync engine will (step 3.6).
    let today: MyDayFeedProvider?

    init() {
        guard let configuration = AppConfig.oauth else {
            account = nil
            accessCheck = nil
            today = nil
            return
        }
        // One of each for the whole app: the HTTP client owns its URLSession,
        // and the token provider must be the only one that writes the
        // Keychain item.
        let http = URLSessionHTTPClient()
        let client = OAuthClient(configuration: configuration, http: http)
        // The item's service is the bundle identifier (decision 22).
        let store = KeychainTokenStore(service: AppConfig.bundleIdentifier)
        let tokens = AccessTokenProvider(client: client, store: store)
        let account = AccountStore(client: client, tokens: tokens, store: store)
        self.account = account
        // Every request to Graph and Substrate goes through it: the bearer
        // token, the host check, the retry after a 401.
        let api = AuthorizedClient(http: http, tokens: tokens)
        let graph = GraphAPI(client: api)
        accessCheck = AccessCheck(graph: graph, tokens: tokens)
        // The only place the app names the undocumented endpoint (§4.2).
        today = MyDayFeedProvider(myDay: SubstrateMyDayService(client: api), graph: graph)
        // Checks the Keychain in the background; until then the account
        // shows what the last launch left.
        Task { await account.loadSavedAccount() }
    }
}
