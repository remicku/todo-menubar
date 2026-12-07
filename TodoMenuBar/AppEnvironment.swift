import Foundation
import KeyboardShortcuts
import Observation
import TodoCore

/// Builds the app's long-lived objects from `TodoCore` once, at launch, and
/// wires them together (PLAN.md §4.1, §4.2).
///
/// Without a usable client ID (`AppConfig.oauth` is `nil`) nothing that talks
/// to Microsoft is built: the app shows "No client ID configured" and has no
/// way to send a request (§4.3).
@MainActor
final class AppEnvironment {
    /// The person's settings (§3.3). Built even without a client ID: the
    /// settings window shows them all the same.
    let preferences: Preferences
    /// Who is signed in. `nil` when no client ID is configured.
    let account: AccountStore?
    /// Proves that both tokens work (step 2.5). `nil` with `account`.
    let accessCheck: AccessCheck?
    /// Reads My Day, plus the tasks due today unless the settings turn
    /// them off (§4.4). `nil` with `account`. The sync engine asks it, or
    /// the official source in its place.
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
    /// The popup the global shortcut opens (§3.2): it adds to `today`.
    /// Built even without a client ID: it says so then, as it says "Sign in
    /// from Settings" while signed out (step 5.3).
    let quickAdd: QuickAddController

    init() {
        // The first code the app runs: SwiftUI builds this object when it
        // builds the app (`@State` in `TodoMenuBarApp`). A second copy quits
        // here, before it touches the token, the cache or the shortcut.
        SingleCopy.quitIfAnotherIsRunning()

        let preferences = Preferences()
        self.preferences = preferences
        guard let configuration = AppConfig.oauth else {
            account = nil
            accessCheck = nil
            provider = nil
            today = nil
            sync = nil
            triggers = nil
            quickAdd = QuickAddController(today: nil, account: nil)
            openQuickAddWithShortcut()
            return
        }
        // Read now, synchronously, so that the panel has content the first
        // time it opens (§4.5), with the changes a quit left unsent (§4.6).
        // A task added goes to the list the settings choose then.
        let today = TodayStore(
            cache: SnapshotStore(directory: Self.dataDirectory),
            outbox: Outbox(directory: Self.dataDirectory),
            today: LocalDay(date: .now, calendar: .current),
            preferences: preferences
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
        let provider = MyDayFeedProvider(myDay: myDay, graph: graph, includesDueTasks: preferences.includesDueTasks)
        self.provider = provider
        // Asked on the main actor before each snapshot is shown: once a
        // sign-out has begun, nothing more reaches the panel or the cache.
        // Ticks and creates go through the official API (§4.2). The
        // official source stands in for My Day when the person chooses it,
        // or when the feed breaks (§4.4).
        let sync = SyncEngine(
            provider: provider,
            // The tasks ticked today in that mode, from the snapshot the last
            // session saved: a quit does not empty "Completed".
            official: DueDateProvider(graph: graph, remembering: today.snapshot),
            source: preferences.todaySource,
            writer: graph,
            myDay: myDay,
            store: today,
            isSignedIn: { account.isSignedIn }
        )
        self.sync = sync
        triggers = SystemTriggers(engine: sync)
        // Return in the popup queues the task in `today`, as the panel's
        // field does; the engine sends it.
        quickAdd = QuickAddController(today: today, account: account)
        openQuickAddWithShortcut()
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
        // Each choice of "Today's tasks" in the settings goes to the engine.
        // The first value is the one it was built with, which changes nothing.
        Task {
            for await source in Observations({ preferences.todaySource }) {
                await sync.setSource(source)
            }
        }
        // "Include tasks due today" goes to the provider, and the panel
        // follows at once: a refresh reads My Day again with it, and sweeps
        // when it comes back on. The first value is the one the provider
        // was built with: no refresh for it.
        Task {
            for await include in Observations({ preferences.includesDueTasks }) {
                guard await provider.includesDueTasks != include else { continue }
                await provider.setIncludesDueTasks(include)
                await sync.refresh(reason: .requested)
            }
        }
        // The settings' Refresh. `dropFirst()`: the first value is the count
        // at launch, which nobody asked for. Presses made during a refresh
        // make one more after it.
        Task {
            for await _ in Observations({ today.refreshesRequested }).dropFirst() {
                await sync.refresh(reason: .requested)
            }
        }
        // Checks the Keychain in the background; until then the account
        // shows what the last launch left.
        Task { await account.loadSavedAccount() }
    }

    /// The shortcut, from any app, opens the quick-add popup or closes it.
    /// On key down, as Spotlight opens: the popup is there before the keys
    /// are released. Called once, at the end of `init`, signed in or not.
    private func openQuickAddWithShortcut() {
        KeyboardShortcuts.onKeyDown(for: .quickAdd) { [quickAdd] in
            quickAdd.toggle()
        }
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
