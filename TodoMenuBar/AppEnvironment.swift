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
    let provider: MyDayFeedProvider?
    /// Today's tasks as the panel will show them, starting with the snapshot
    /// the last session saved (step 3.5). `nil` with `account`. Nothing
    /// fills it yet: the sync engine will (step 3.6).
    let today: TodayStore?

    init() {
        guard let configuration = AppConfig.oauth else {
            account = nil
            accessCheck = nil
            provider = nil
            today = nil
            return
        }
        // Read now, synchronously, so that the panel has content the first
        // time it opens (§4.5).
        let today = TodayStore(
            cache: SnapshotStore(directory: Self.cacheDirectory),
            today: LocalDay(date: .now, calendar: .current)
        )
        self.today = today
        // One of each for the whole app: the HTTP client owns its URLSession,
        // and the token provider must be the only one that writes the
        // Keychain item.
        let http = URLSessionHTTPClient()
        let client = OAuthClient(configuration: configuration, http: http)
        // The item's service is the bundle identifier (decision 22).
        let store = KeychainTokenStore(service: AppConfig.bundleIdentifier)
        let tokens = AccessTokenProvider(client: client, store: store)
        // Signing out deletes the cached tasks too (§4.3).
        let account = AccountStore(client: client, tokens: tokens, store: store) {
            today.forget()
        }
        self.account = account
        // Every request to Graph and Substrate goes through it: the bearer
        // token, the host check, the retry after a 401.
        let api = AuthorizedClient(http: http, tokens: tokens)
        let graph = GraphAPI(client: api)
        accessCheck = AccessCheck(graph: graph, tokens: tokens)
        // The only place the app names the undocumented endpoint (§4.2).
        provider = MyDayFeedProvider(myDay: SubstrateMyDayService(client: api), graph: graph)
        // Checks the Keychain in the background; until then the account
        // shows what the last launch left.
        Task { await account.loadSavedAccount() }
    }

    /// Where the app keeps `snapshot.json`: a folder named after the bundle
    /// identifier in Application Support, Apple's usual place for an app's
    /// own files. The sandbox already puts Application Support inside the
    /// app's container (`~/Library/Containers/<bundle identifier>/…`); the
    /// folder keeps the files in their place if the sandbox is ever turned
    /// off (decision 13).
    private static var cacheDirectory: URL {
        URL.applicationSupportDirectory.appending(path: AppConfig.bundleIdentifier, directoryHint: .isDirectory)
    }
}
