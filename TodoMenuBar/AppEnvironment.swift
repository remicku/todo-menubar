import Foundation
import KeyboardShortcuts
import Observation
import os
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
    /// with `account`. The sync engine asks it; step 6.3 gives it the
    /// "Include tasks due today" setting.
    let provider: MyDayFeedProvider?
    /// Today's tasks as the panel shows them, starting with the snapshot and
    /// the changes not sent that the last session saved. `nil` with
    /// `account`.
    let today: TodayStore?
    /// Keeps `today` fresh while someone is signed in (§4.5), and sends the
    /// ticks and the new tasks the panel queues in `today` (§4.6). `nil`
    /// with `account`. The
    /// panel tells it when it opens and closes (`setPanelVisible(_:)`).
    let sync: SyncEngine?
    /// Hands the Mac's wake, day and network events to `sync`.
    private let triggers: SystemTriggers?

    init() {
        // Step 5.1: the quick-add shortcut only writes a log line, which shows
        // that the recorded shortcut works from any app; step 5.2 makes it
        // open the quick-add panel. Set before the client ID check: the
        // popup exists signed out too (it says "Sign in from Settings").
        KeyboardShortcuts.onKeyDown(for: .quickAdd) {
            Self.logger.debug("quick-add shortcut pressed")
        }

        guard let configuration = AppConfig.oauth else {
            account = nil
            accessCheck = nil
            provider = nil
            today = nil
            sync = nil
            triggers = nil
            return
        }
        // Read now, synchronously, so that the panel has content the first
        // time it opens (§4.5), with the changes a quit left unsent (§4.6).
        let today = TodayStore(
            cache: SnapshotStore(directory: Self.dataDirectory),
            outbox: Outbox(directory: Self.dataDirectory),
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
        // Signing out deletes the cached tasks and the changes not sent too
        // (§4.3).
        let account = AccountStore(client: client, tokens: tokens, store: store) {
            today.forget()
        }
        self.account = account
        // Every request to Graph and Substrate goes through it: the bearer
        // token, the host check, the retry after a 401.
        let api = AuthorizedClient(http: http, tokens: tokens)
        let graph = GraphAPI(client: api)
        accessCheck = AccessCheck(graph: graph, tokens: tokens)
        // The only place the app names the undocumented endpoint (§4.2): it
        // reads My Day for the provider, and puts new tasks in it for the
        // engine.
        let myDay = SubstrateMyDayService(client: api)
        let provider = MyDayFeedProvider(myDay: myDay, graph: graph)
        self.provider = provider
        // Asked on the main actor before each snapshot is shown: once a
        // sign-out has begun, nothing more reaches the panel or the cache.
        // Ticks and creates go through the official API (§4.2).
        let sync = SyncEngine(
            provider: provider,
            writer: graph,
            myDay: myDay,
            store: today,
            isSignedIn: { account.isSignedIn }
        )
        self.sync = sync
        triggers = SystemTriggers(engine: sync)
        // Sync exactly while someone is signed in. `Observations` (macOS 26)
        // gives the value now, then again each time it changes: at launch,
        // after a sign-in, at sign-out, and when the Keychain turns out to
        // hold no token.
        Task {
            for await isSignedIn in Observations({ account.isSignedIn }) {
                if isSignedIn {
                    await sync.start()
                } else {
                    await sync.stop()
                }
            }
        }
        // Checks the Keychain in the background; until then the account
        // shows what the last launch left.
        Task { await account.loadSavedAccount() }
    }

    /// The panel opened or closed: the engine refreshes when it opens, and
    /// polls faster while it is open (§4.5).
    ///
    /// The call to the engine runs in a task, since a view's `onAppear`
    /// cannot wait. Tasks made here start in the order they are made, on
    /// the main actor, and reach the engine in that order: an opening and
    /// the closing that follows it are never swapped.
    func setPanelVisible(_ visible: Bool) {
        guard let sync else { return }
        Task { await sync.setPanelVisible(visible) }
    }

    /// The subsystem is the bundle identifier (decision 22), as in `TodoCore`.
    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "QuickAdd")

    /// Where the app keeps `snapshot.json` and `outbox.json`: a folder named
    /// after the bundle identifier in Application Support, Apple's usual
    /// place for an app's own files. The sandbox already puts Application
    /// Support inside the app's container
    /// (`~/Library/Containers/<bundle identifier>/…`); the folder keeps the
    /// files in their place if the sandbox is ever turned off (decision 13).
    private static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: AppConfig.bundleIdentifier, directoryHint: .isDirectory)
    }
}
