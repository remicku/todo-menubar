import Foundation
import os

/// Keeps today's tasks fresh (PLAN.md §4.5): runs the refreshes, one at a
/// time, on a timer and when something happens, hands each snapshot to
/// `TodayStore`, and tells it what to say in the sync indicator.
///
/// **When it refreshes.** At `start()`; every 15 s while the panel is open
/// and every 60 s while it is closed; when the panel opens, the Mac wakes,
/// the network comes back (`networkChanged(isOnline:)`) or the day changes;
/// and 1.5 s after a write. A
/// failure waits 2 s, 5 s, 15 s, 60 s, then 5 minutes, unless the server
/// asked for its own wait (`Retry-After`), which wins; during that wait the
/// events above are ignored, and the timer tries again when it ends. After
/// a refusal that only a sign-in can fix, the timer stops: only events try
/// again.
///
/// **One refresh at a time.** A refresh asked for while one runs joins it.
/// Two kinds need data newer than what the running one reads, and get one
/// more refresh after it instead: a write (it may have landed after the
/// running refresh read the feed) and a new day (the running one reads the
/// old day). So does the panel opening during a refresh that does not know
/// it is open, since an opening panel sweeps sooner (§4.4).
///
/// **Signing out.** `stop()` cancels everything and forgets what it knew.
/// A snapshot that comes back afterwards, from a request sent before, is
/// never shown: the engine checks the session it started with, and, on the
/// main actor at the moment of showing, that someone is still signed in.
/// Showing it would save it again, after the sign-out deleted the cache.
///
/// An actor: triggers come from any thread, and its state changes one call
/// at a time. The work waits on an injected clock, so tests move time
/// forward without sleeping.
public actor SyncEngine {
    /// Why a refresh is asked for.
    public enum Reason: Hashable, Sendable {
        /// The panel just opened: someone is looking.
        case panelOpened
        /// The Mac woke from sleep (`NSWorkspace.didWakeNotification`).
        case wake
        /// The calendar day changed (`NSCalendarDayChanged`).
        case dayChanged
        /// A write succeeded 1.5 s ago (`writeSucceeded()`).
        case write
    }

    // MARK: Timing (§4.5)

    static let pollIntervalWhileVisible: Duration = .seconds(15)
    static let pollIntervalWhileHidden: Duration = .seconds(60)
    static let refreshDelayAfterWrite: Duration = .milliseconds(1500)
    /// With the Mac online, ten minutes without a refresh that works turn
    /// the indicator orange (`SyncStatus.stalled`).
    static let watchdogDelay: Duration = .seconds(10 * 60)

    // MARK: Dependencies

    private let provider: any TodayProvider
    private let store: TodayStore
    private let isSignedIn: @MainActor @Sendable () -> Bool
    /// Makes the waits, on the clock given to `init` (`sleeper(for:)`).
    private let makeSleeper: @Sendable (Duration) -> @Sendable () async throws -> Void
    /// The time of day: the day to read, and the times the indicator shows.
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    // MARK: State

    private var isStarted = false
    /// Moves at each `stop()`. Work started in an earlier session finds a
    /// different number when it comes back, and changes nothing.
    private var session = 0
    private var isPanelVisible = false
    /// What the Mac says about its network (`networkChanged(isOnline:)`).
    private var isOnline = true

    /// The refresh under way. `forPanel`: it was asked for by the panel
    /// opening.
    private var current: (id: Int, task: Task<Void, Never>, forPanel: Bool)?
    /// One more refresh, to start when `current` ends.
    private var queued: Task<Void, Never>?
    private var queuedForPanel = false
    private var lastRunID = 0

    /// A refresh runs and has not delivered its first snapshot yet.
    private var isRefreshing = false
    private var lastSuccess: Date?
    /// Failures in a row, for the backoff.
    private var failures = 0
    /// The last refresh failed: whether for lack of a network, and when the
    /// timer tries again. `nil` once a refresh works.
    private var lastFailure: (offline: Bool, nextTry: Date)?
    private var signInRequired = false
    /// The end of the wait the server asked for (`Retry-After`).
    private var holdUntil: Date?
    /// Ten minutes passed since the last success (or the start) without
    /// another one. Read by tests.
    private(set) var watchdogTripped = false

    private var timer: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var afterWrite: Task<Void, Never>?

    /// How many `refresh(reason:)` calls wait for a refresh to end. Tests
    /// read it to know that a call has joined one.
    private(set) var waiters = 0

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// the kind of an error only: never a title, an ID or a URL.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "SyncEngine"
    )

    /// - Parameters:
    ///   - provider: reads today's tasks: `MyDayFeedProvider` in the app.
    ///   - store: shows them, and the indicator.
    ///   - isSignedIn: asked on the main actor before each snapshot is
    ///     shown: `AccountStore.isSignedIn` in the app.
    ///   - clock: what the timers wait on. Tests pass one they move by hand.
    ///     Generic rather than `any Clock`, so that its own `Instant` type
    ///     is known where deadlines are computed.
    ///   - now: the time of day, on the same time line as `clock` in tests.
    ///   - calendar: gives today's date. The default follows the user's time
    ///     zone when it changes.
    public init<C: Clock<Duration>>(
        provider: any TodayProvider,
        store: TodayStore,
        isSignedIn: @escaping @MainActor @Sendable () -> Bool,
        clock: C = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.provider = provider
        self.store = store
        self.isSignedIn = isSignedIn
        // The deadline is read from the clock when the wait is made, on the
        // actor, not when it starts: a task may start late, and its wait
        // must not move with it.
        makeSleeper = { delay in
            let deadline = clock.now.advanced(by: delay)
            return { try await clock.sleep(until: deadline, tolerance: nil) }
        }
        self.now = now
        self.calendar = calendar
    }

    // MARK: Lifecycle

    /// Starts syncing: a refresh at once, then the timer. The app calls it
    /// when someone is signed in. Does nothing if already started.
    ///
    /// Returns once the refresh has started, not when it ends.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        armWatchdog()
        startRun(forPanel: false)
    }

    /// Stops syncing and forgets everything: the app calls it at sign-out.
    /// The refresh under way is cancelled, and nothing it brings back is shown.
    public func stop() async {
        guard isStarted else { return }
        isStarted = false
        session += 1
        for task in [current?.task, queued, timer, watchdog, afterWrite] {
            task?.cancel()
        }
        current = nil
        queued = nil
        queuedForPanel = false
        timer = nil
        watchdog = nil
        afterWrite = nil
        isRefreshing = false
        lastSuccess = nil
        failures = 0
        lastFailure = nil
        signInRequired = false
        holdUntil = nil
        watchdogTripped = false
        await publishStatus()
    }

    // MARK: Events

    /// Refreshes now for `reason`, or joins the refresh under way, and
    /// returns when the refresh that covers it has ended. Does nothing
    /// before `start()`, or while the server's `Retry-After` wait runs.
    public func refresh(reason: Reason) async {
        guard isStarted else { return }
        if reason == .dayChanged {
            // Greys yesterday's tasks at once, even if no refresh can run.
            await publishToday(currentDay())
            guard isStarted else { return }
        }
        if let holdUntil, now() < holdUntil { return }
        let run = requestRun(
            forPanel: reason == .panelOpened,
            needsFreshRead: reason == .write || reason == .dayChanged
        )
        waiters += 1
        await run.value
        waiters -= 1
    }

    /// The panel opened or closed. Open, it refreshes at once, then every
    /// 15 s instead of 60 (from the next refresh on).
    public func setPanelVisible(_ visible: Bool) async {
        // Debug level, like "refresh ok": the panel cannot be opened from a
        // script (PLAN.md M6), so a live `log stream --level debug` is how
        // one sees that the app noticed it open and close.
        Self.logger.debug("panel \(visible ? "opened" : "closed", privacy: .public)")
        isPanelVisible = visible
        if visible {
            await refresh(reason: .panelOpened)
        }
    }

    /// The Mac's network changed (`NWPathMonitor`). Offline, the indicator
    /// says so; back online, a refresh starts at once.
    ///
    /// Returns without waiting for that refresh: the changes come one after
    /// the other from one loop, and the next one must not wait seconds.
    public func networkChanged(isOnline: Bool) async {
        let returned = isOnline && !self.isOnline
        self.isOnline = isOnline
        guard isStarted else { return }
        if returned, holdUntil.map({ now() >= $0 }) ?? true {
            _ = requestRun(forPanel: false, needsFreshRead: false)
        }
        await publishStatus()
    }

    /// A write reached Microsoft: refresh 1.5 s later (§4.5), so that the
    /// panel shows what the server made of it. Writes close together make
    /// one refresh, 1.5 s after the last.
    public func writeSucceeded() {
        guard isStarted else { return }
        afterWrite?.cancel()
        let sleep = sleeper(for: Self.refreshDelayAfterWrite)
        afterWrite = Task {
            do { try await sleep() } catch { return }
            await self.refresh(reason: .write)
        }
    }

    // MARK: Runs

    /// The refresh that will answer a request: the one under way, one more
    /// after it, or a new one.
    private func requestRun(forPanel: Bool, needsFreshRead: Bool) -> Task<Void, Never> {
        // A refresh already waits for the one under way: it is newer than
        // anything this request needs.
        if let queued {
            queuedForPanel = queuedForPanel || forPanel
            return queued
        }
        guard let current else { return startRun(forPanel: forPanel) }
        guard needsFreshRead || (forPanel && !current.forPanel) else { return current.task }
        queuedForPanel = forPanel
        let previous = current.task
        let session = session
        let next = Task {
            await previous.value
            await self.startQueued(session: session)
        }
        queued = next
        return next
    }

    private func startQueued(session: Int) async {
        guard session == self.session else { return }
        let forPanel = queuedForPanel
        queued = nil
        queuedForPanel = false
        await startRun(forPanel: forPanel).value
    }

    @discardableResult
    private func startRun(forPanel: Bool) -> Task<Void, Never> {
        // The timer is set again when this refresh ends.
        timer?.cancel()
        timer = nil
        lastRunID += 1
        let id = lastRunID
        let session = session
        let task = Task { await self.perform(id: id, forPanel: forPanel, session: session) }
        current = (id, task, forPanel)
        return task
    }

    /// What became of one refresh.
    private enum Outcome {
        /// At least one snapshot was shown.
        case delivered
        /// No snapshot: the provider threw this.
        case failed(any Error)
        /// The stream ended without a snapshot or an error, or the account
        /// signed out on the main actor: nothing to learn from it.
        case nothing
    }

    private func perform(id: Int, forPanel: Bool, session: Int) async {
        let day = currentDay()
        await publishToday(day)
        guard session == self.session else { return }
        isRefreshing = true
        await publishStatus()
        guard session == self.session else { return }

        let outcome = await read(day, forPanel: forPanel, session: session)
        guard session == self.session else { return }
        isRefreshing = false
        if current?.id == id {
            current = nil
        }
        switch outcome {
        case .delivered:
            scheduleTimer(after: pollInterval)
        case .failed(let error):
            recordFailure(error)
        case .nothing:
            // Signed out on the main actor (`stop()` follows), or a stream
            // that broke its promise: poll as usual either way.
            scheduleTimer(after: pollInterval)
        }
        await publishStatus()
    }

    /// Reads the provider's snapshots to the end and shows each one. The
    /// first one makes the refresh a success: the provider throws only
    /// before it (`TodayProvider`), and the rest of the stream is the
    /// slow part, which the indicator does not wait for.
    private func read(_ day: LocalDay, forPanel: Bool, session: Int) async -> Outcome {
        var delivered = false
        do {
            for try await snapshot in provider.snapshots(for: day, panelOpened: forPanel) {
                guard session == self.session, await deliver(snapshot), session == self.session else {
                    return delivered ? .delivered : .nothing
                }
                if !delivered {
                    delivered = true
                    // Debug level: not kept by macOS, seen in a live
                    // `log stream --level debug` only. A count, no title.
                    Self.logger.debug("refresh ok: \(snapshot.tasks.count, privacy: .public) tasks")
                    recordSuccess()
                    await publishStatus()
                }
            }
        } catch {
            return delivered ? .delivered : .failed(error)
        }
        return delivered ? .delivered : .nothing
    }

    private var pollInterval: Duration {
        isPanelVisible ? Self.pollIntervalWhileVisible : Self.pollIntervalWhileHidden
    }

    private func recordSuccess() {
        isRefreshing = false
        lastSuccess = now()
        failures = 0
        lastFailure = nil
        signInRequired = false
        holdUntil = nil
        watchdogTripped = false
        armWatchdog()
    }

    private func recordFailure(_ error: any Error) {
        let kind = RetryPolicy.classify(error)
        switch kind {
        case .cancelled:
            // Abandoned work, not a failure: poll as usual.
            scheduleTimer(after: pollInterval)
        case .auth:
            signInRequired = true
            Self.logger.notice("refresh refused, sign-in required: \(AccessCheck.summary(of: error), privacy: .public)")
        case .transient, .structural:
            failures += 1
            let delay = RetryPolicy.delay(after: kind, failures: failures) ?? RetryPolicy.backoff(afterFailures: failures)
            if case .transient(let retryAfter?) = kind {
                holdUntil = now().addingTimeInterval(retryAfter / .seconds(1))
            } else {
                holdUntil = nil
            }
            lastFailure = (RetryPolicy.isOffline(error), now().addingTimeInterval(delay / .seconds(1)))
            scheduleTimer(after: delay)
            Self.logger.error("refresh failed (\(self.failures, privacy: .public) in a row): \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }

    // MARK: Timers

    private func scheduleTimer(after delay: Duration) {
        timer?.cancel()
        let sleep = sleeper(for: delay)
        let session = session
        timer = Task {
            do { try await sleep() } catch { return }
            // The task runs on the actor (it was made there): no `await`.
            self.timerFired(session: session)
        }
    }

    private func timerFired(session: Int) {
        guard session == self.session else { return }
        timer = nil
        // Not through `refresh(reason:)`: this is the try that the
        // `Retry-After` wait was waiting for. Nobody waits for its end.
        _ = requestRun(forPanel: false, needsFreshRead: false)
    }

    /// Ten minutes from now, the watchdog trips unless a success re-arms it.
    private func armWatchdog() {
        watchdog?.cancel()
        let sleep = sleeper(for: Self.watchdogDelay)
        let session = session
        watchdog = Task {
            do { try await sleep() } catch { return }
            await self.watchdogFired(session: session)
        }
    }

    private func watchdogFired(session: Int) async {
        guard session == self.session else { return }
        watchdogTripped = true
        Self.logger.error("watchdog: no refresh has worked for ten minutes")
        await publishStatus()
    }

    /// A wait of `delay` from now, as a function to call later.
    private func sleeper(for delay: Duration) -> @Sendable () async throws -> Void {
        makeSleeper(delay)
    }

    /// Returns once no refresh runs or waits to run. For tests: a timer that
    /// has not fired yet is not waited for.
    func settled() async {
        while true {
            if let queued {
                await queued.value
            } else if let current {
                await current.task.value
            } else {
                return
            }
        }
    }

    // MARK: Output, on the main actor

    private func currentDay() -> LocalDay {
        LocalDay(date: now(), calendar: calendar)
    }

    /// What the indicator says, from what the engine knows (§3.1).
    private func currentStatus() -> SyncStatus {
        guard isStarted else { return .idle }
        if signInRequired { return .signInRequired }
        // The watchdog is for a Mac that is online.
        guard isOnline else { return .offline }
        let status: SyncStatus =
            if isRefreshing {
                .syncing
            } else if let lastFailure {
                lastFailure.offline ? .offline : .failing(nextTry: lastFailure.nextTry)
            } else if let lastSuccess {
                .synced(at: lastSuccess)
            } else {
                .syncing
            }
        // A failure is orange already, and says when the next try comes.
        if watchdogTripped, case .failing = status {
            return status
        }
        return watchdogTripped ? .stalled(lastSuccess: lastSuccess) : status
    }

    private func publishStatus() async {
        let status = currentStatus()
        await MainActor.run { [store] in
            // Observation tells the views about every assignment, equal or not.
            if store.status != status {
                store.status = status
            }
        }
    }

    private func publishToday(_ day: LocalDay) async {
        await MainActor.run { [store] in
            if store.today != day {
                store.today = day
            }
        }
    }

    /// Shows `snapshot`, unless the account signed out meanwhile. Checked on
    /// the main actor, where `AccountStore` changes its state: a sign-out
    /// that has begun is always seen.
    private func deliver(_ snapshot: TodaySnapshot) async -> Bool {
        await MainActor.run { [store, isSignedIn] in
            guard isSignedIn() else { return false }
            store.show(snapshot)
            return true
        }
    }
}
