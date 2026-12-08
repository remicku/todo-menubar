import Foundation

/// When the app stops reading My Day and lists the tasks due today and
/// overdue instead (PLAN.md §4.4, step 6.2), and when it tries My Day again.
///
/// A value with no clock and no I/O: `SyncEngine` tells it what came of each
/// read of the feed, and asks it what the next refresh should read.
///
/// - **Three failures in a row that a retry will not fix** (an HTTP 400,
///   403, 404 or 410, an answer the app cannot read, a refused consent:
///   `RetryPolicy.FailureKind.structural`) switch the session to the
///   official source. Microsoft changed or closed the undocumented endpoint
///   (risk 1), and the panel had better show something true. `SyncEngine`
///   also reports as structural a feed whose sign-in is refused, or whose
///   host cannot be reached, while Graph answers (steps 6.2, 6.6).
/// - **A failure that a retry may fix** (no network, a timeout, 429, 5xx)
///   never counts: the last snapshot stays on screen, as for any refresh.
///   It does not break the run either: only a read of the feed that works
///   starts the count again. A network that comes and goes must not keep a
///   broken feed in place.
/// - **While the fallback lasts**, the feed is tried again every 30 minutes
///   (`read(at:)` says `.probe`). The first try that works brings My Day
///   back.
///
/// The fallback lasts for the session: `SyncEngine` starts with a new
/// policy at each `start()`, and when the person picks a source in the
/// settings.
struct FallbackPolicy: Equatable, Sendable {
    /// Structural failures of the feed in a row that switch to the official
    /// source (§4.4).
    static let failuresBeforeFallback = 3
    /// How long the fallback waits before it tries the feed again (§4.4).
    static let probeInterval: TimeInterval = 30 * 60

    /// What a refresh reads.
    enum Read: Equatable, Sendable {
        /// The My Day feed.
        case myDay
        /// The feed once more, while the fallback lasts: if it works, My
        /// Day is back; if not, the official source is read in the same
        /// refresh.
        case probe
        /// The official source only.
        case official
    }

    /// Structural failures of the feed since it last worked.
    private(set) var failuresInARow = 0
    /// While the fallback lasts: when the feed was last tried, by the
    /// switch or by a probe. `nil` while the app reads My Day.
    private(set) var lastFeedTry: Date?

    /// Whether the session lists tasks by due date in place of My Day.
    var isFallingBack: Bool {
        lastFeedTry != nil
    }

    /// What the refresh that starts at `date` reads.
    func read(at date: Date) -> Read {
        guard let lastFeedTry else { return .myDay }
        // A clock set back counts as time passed, so that the probe is not
        // put off by the length of the change.
        let elapsed = date.timeIntervalSince(lastFeedTry)
        return elapsed >= Self.probeInterval || elapsed < 0 ? .probe : .official
    }

    /// The feed answered: My Day is read again, and a new run of failures
    /// starts from zero.
    mutating func myDayWorked() {
        failuresInARow = 0
        lastFeedTry = nil
    }

    /// The feed failed at `date` with a failure of `kind`.
    ///
    /// - Returns: whether this failure switched to the official source: the
    ///   third structural one in a row. The caller then reads the official
    ///   source in the same refresh.
    mutating func myDayFailed(_ kind: RetryPolicy.FailureKind, at date: Date) -> Bool {
        if isFallingBack {
            // A probe that failed: the next one is 30 minutes from now.
            lastFeedTry = date
            return false
        }
        guard kind == .structural else { return false }
        failuresInARow += 1
        guard failuresInARow >= Self.failuresBeforeFallback else { return false }
        lastFeedTry = date
        return true
    }
}
