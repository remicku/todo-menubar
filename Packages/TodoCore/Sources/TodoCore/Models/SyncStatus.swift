import Foundation

/// What the sync indicator at the bottom of the panel says (PLAN.md §3.1,
/// §4.5). `SyncEngine` decides it, `TodayStore.status` holds it, and the app
/// turns it into words and a colour (step 3.7): `TodoCore` holds no
/// user-visible text (decision 18).
public enum SyncStatus: Hashable, Sendable {
    /// Not syncing: nobody is signed in, or the engine has not started.
    case idle
    /// A refresh is under way and its first answer has not come yet ("Syncing…").
    case syncing
    /// The last refresh worked, at that time ("Synced 12 sec. ago", green).
    case synced(at: Date)
    /// No network: the Mac says so, or the last refresh could not reach
    /// Microsoft for lack of a connection (grey).
    case offline
    /// The last refresh failed; the next try is at `nextTry` ("Error ·
    /// retrying in 30 sec.", orange).
    case failing(nextTry: Date)
    /// The watchdog: the Mac is online, and nothing has worked for ten
    /// minutes or more, while the engine believed all was well, still
    /// waited for an answer, or took a failure for the lack of a network
    /// (orange). `lastSuccess` is `nil` when no refresh has worked since the
    /// engine started.
    case stalled(lastSuccess: Date?)
    /// Microsoft no longer accepts the account's sign-in (red). The engine
    /// stops polling; only an event (the panel opening, a wake, the network
    /// coming back) tries again, until a new sign-in (step 4.5).
    case signInRequired
}
