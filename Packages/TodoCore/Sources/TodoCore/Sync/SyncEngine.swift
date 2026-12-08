import Foundation
import Observation
import os

/// Keeps today's tasks fresh (PLAN.md §4.5): runs the refreshes, one at a
/// time, on a timer and when something happens, hands each snapshot to
/// `TodayStore`, and tells it what to say in the sync indicator. It also
/// sends the changes made in the panel (§4.6).
///
/// **When it refreshes.** At `start()`; every 15 s while the panel is open
/// and every 60 s while it is closed; when the panel opens, the Mac wakes,
/// the network comes back (`networkChanged(isOnline:)`) or the day changes;
/// when the person asks (the settings' Refresh, step 6.3); and 1.5 s after
/// a write. A
/// failure waits 2 s, 5 s, 15 s, 60 s, then 5 minutes, unless the server
/// asked for its own wait (`Retry-After`), which wins; during that wait the
/// events above are ignored, and the timer tries again when it ends. After
/// a refusal that only a sign-in can fix, the timer stops: only events try
/// again. When the network comes back, the backoff starts again from 2 s,
/// and the watchdog counts from then (step 6.6): the failures and the time
/// without a network were the network's, and the indicator said "Offline".
///
/// The waits run on a clock that stops while the Mac sleeps (the default
/// `SuspendingClock`): after a night, the wake alone refreshes, and the
/// watchdog does not count the night (step 6.6).
///
/// **One refresh at a time.** A refresh asked for while one runs joins it.
/// Two kinds need data newer than what the running one reads, and get one
/// more refresh after it instead: a write (it may have landed after the
/// running refresh read the feed) and a new day (the running one reads the
/// old day), and so does what the person asks for (a setting may have
/// changed what to read). So does a request more urgent than the refresh
/// under way (`ReadUrgency`): the panel opening, or the person asking,
/// reads the due-today sweep at once, where a timer keeps its rhythm (§4.4).
///
/// **Two sources** (§4.4, step 6.2). The engine reads My Day
/// (`MyDayFeedProvider`) unless the person chose the tasks due today and
/// overdue in the settings (`setSource(_:)`), which it then reads from the
/// official API alone (`DueDateProvider`). Reading My Day, it switches to
/// the official source by itself when the feed breaks (`FallbackPolicy`):
/// three failures in a row that a retry will not fix, after which the feed
/// is tried again every 30 minutes. A feed whose sign-in Microsoft refuses
/// while Graph's works (a consent of the undocumented API alone, §4.3) is
/// read from the official source at once, and counts toward the switch;
/// when Graph refuses too, the account needs a sign-in. So does a feed
/// whose host cannot be reached while the Mac is online
/// (`RetryPolicy.isUnreachableHost`: a host blocked on the Mac or on its
/// network), if Graph answers; if Graph fails too, it is the network, and
/// nothing counts (step 6.6). Each snapshot is
/// labelled with its source (`TodaySnapshot.Source`): the panel's title
/// and its banner follow it. While reading the official source with the
/// panel closed, the engine polls every 5 minutes, as decision 29 sweeps,
/// since each read costs a request per list.
///
/// **Writes.** The engine watches the store's queue of pending operations
/// and sends them one at a time, oldest first, while refreshes go on. A
/// tick goes to Graph. A new task takes two steps (§4.6): Graph creates it
/// in the list chosen when it was added, the default list unless the
/// settings say otherwise, then Substrate puts it in My Day, today, an hour
/// above the top task (decision 27); while the panel lists tasks by due
/// date, Graph gives it today as its due date instead. A retry sends only
/// the step left.
/// What the engine does with each answer is the table of §4.6:
///
/// - **Done**: the operation stays on screen until a refresh that starts
///   after the answer brings its snapshot; one comes 1.5 s later.
/// - **404**: the task was deleted on another device. Nothing to send any
///   more; a refresh comes at once, and the task leaves with it. (A 404 to
///   the creation itself is about the list: it is refused like a 400.)
/// - **No network, 429, 5xx, a timeout**: the operation stays first in the
///   queue and is tried again after the backoff of refreshes, counted
///   apart (2 s, 5 s, 15 s, 60 s, then every 5 minutes), or the server's
///   `Retry-After`. A write that failed for lack of a network goes at once
///   when the network comes back, or when a refresh works.
/// - **A create whose answer never came** (a timeout, a lost connection, a
///   5xx, the app quit while it was out): Graph may have made the task.
///   The next try first looks for an open task of the task's list with
///   the same title, created since the request went, and creates one only
///   if there is none. The store writes down that the request goes before
///   it leaves, so that this holds after a quit too.
/// - **401 after a new token**: the operation stays, and the indicator says
///   "Sign-in required"; an event that refreshes tries again.
/// - **Another 4xx**: the operation leaves the queue, and its row says it
///   could not be saved, with "Retry"; a tick goes back to what the
///   snapshot says. A task created by Graph and refused by My Day stays in
///   its list, and its row says "Not in My Day".
/// - **Older than 24 hours** when its turn comes: dropped without being
///   sent, and the panel says that a change could not be sent.
///
/// The operations not answered yet live in the store, which keeps them in
/// `outbox.json`: those left at a quit are sent after the next `start()`.
///
/// Each confirmed write is also handed to the provider
/// (`TodayProvider.apply(_:toTask:)`), which may keep tasks from an
/// earlier read.
///
/// **Signing out.** `stop()` cancels everything and forgets what it knew.
/// A snapshot that comes back afterwards, from a request sent before, is
/// never shown: the engine checks the session it started with, and, on the
/// main actor at the moment of showing, that someone is still signed in.
/// Showing it would save it again, after the sign-out deleted the cache.
///
/// **Logs** (step 6.6), subsystem the bundle identifier, category
/// `SyncEngine`, at notice level or above so that macOS keeps them: the
/// start and the stop, the network lost and back, a wake, a new day, each
/// failure and the success that ends a run of them, each write done or
/// failed (its kind, never a title or an ID), the fallback, the watchdog;
/// and about once an hour, a summary of the refreshes and writes since the
/// last one, with the time of the last success, so that days of running
/// can be read back afterwards (`docs/test-matrix.md`).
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
        /// A write succeeded 1.5 s ago, or found its task deleted.
        case write
        /// The person asked for it (step 6.3): the settings' Refresh, or a
        /// setting that changes what a refresh reads ("Include tasks due
        /// today"). Everything is read again, the due-today sweep included
        /// unless its last try failed less than a minute ago
        /// (`ReadUrgency.now`, as when the panel opens), and with data newer
        /// than a refresh under way may have read.
        case requested
    }

    // MARK: Timing (§4.5)

    static let pollIntervalWhileVisible: Duration = .seconds(15)
    static let pollIntervalWhileHidden: Duration = .seconds(60)
    /// With the panel closed, the official source is read this often, as
    /// the due-today sweep of Mode A (decision 29): a read costs a request
    /// per list.
    static let officialPollIntervalWhileHidden: Duration = .seconds(5 * 60)
    static let refreshDelayAfterWrite: Duration = .milliseconds(1500)
    /// How far above the top of My Day a new task goes (decision 27). The
    /// phone adds about 70 minutes (S4); any step works, since the values
    /// only sort.
    static let myDayOrderStep: TimeInterval = 60 * 60
    /// With the Mac online, ten minutes without a refresh that works turn
    /// the indicator orange (`SyncStatus.stalled`).
    static let watchdogDelay: Duration = .seconds(10 * 60)
    /// An operation not sent within this time after the person acted is
    /// given up when its turn comes (§4.6): a tick made days ago may no
    /// longer be what the person wants.
    static let operationLifetime: TimeInterval = 24 * 60 * 60
    /// When the app looks for a task an earlier `POST` may have made, how
    /// long before that request the task may have been created by
    /// Microsoft's clock: room for the Mac's clock to be a little ahead.
    /// Only an open task with the same title, made by another device in
    /// that minute, could be taken for it.
    static let createLookupMargin: TimeInterval = 60
    /// How often the log gets a summary of what the engine did (`Tally`).
    static let summaryInterval: TimeInterval = 60 * 60

    // MARK: Dependencies

    /// Reads My Day: `MyDayFeedProvider` in the app.
    private let provider: any TodayProvider
    /// Reads the tasks due today and overdue from the official API:
    /// `DueDateProvider` in the app.
    private let official: any TodayProvider
    /// Sends the pending operations: `GraphAPI` in the app.
    private let writer: any TaskWriter
    /// Puts a new task in My Day: `SubstrateMyDayService` in the app.
    private let myDay: any MyDayService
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
    /// The person's choice in the settings.
    private var source: TodaySource
    /// When My Day gives way to the official source, and when it is tried
    /// again (§4.4). A new one at each start and at each choice of source.
    private var policy = FallbackPolicy()
    private var isPanelVisible = false
    /// What the Mac says about its network (`networkChanged(isOnline:)`).
    private var isOnline = true

    /// The refresh under way, and how urgent it is for the provider's slow
    /// part: whether it was asked for by the panel opening or by the person.
    private var current: (id: Int, task: Task<Void, Never>, urgency: ReadUrgency)?
    /// One more refresh, to start when `current` ends, as urgent as the most
    /// urgent request it answers.
    private var queued: Task<Void, Never>?
    private var queuedUrgency = ReadUrgency.routine
    private var lastRunID = 0

    /// A refresh runs and has not delivered its first snapshot yet.
    private var isRefreshing = false
    private var lastSuccess: Date?
    /// Failures in a row, for the backoff. The network's return sets it
    /// back to zero.
    private var failures = 0
    /// Failures since the last success, for the log: the network's return
    /// leaves it, so that the log says how long the run was (step 6.6).
    private var failuresInARow = 0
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

    // MARK: Writes (§4.6)

    /// Watches the store, and starts the writes when the panel queues one.
    private var queueWatcher: Task<Void, Never>?
    /// The write loop, while it runs.
    private var writing: Task<Void, Never>?
    /// Writes were asked for while the write loop ran: it looks at the
    /// queue again before it ends.
    private var writesRequested = false
    /// Failed writes in a row, for their backoff.
    private var writeFailures = 0
    /// The wait after a failed write. `offline`: it failed for lack of a
    /// network, and a sign that the network works ends the wait early.
    private var writeRetry: (task: Task<Void, Never>, offline: Bool)?
    /// The last `CommittedOrder` this session wrote, and its day. A second
    /// task added before a refresh brings the first must go above it, and
    /// the snapshot does not know it yet.
    private var lastMyDayOrder: (day: LocalDay, order: Date)?

    /// How many `refresh(reason:)` calls wait for a refresh to end. Tests
    /// read it to know that a call has joined one.
    private(set) var waiters = 0

    /// What the engine did since the last summary in the log, written
    /// about once an hour (`countAndSummarize`). The failures are logged
    /// one by one already; the summary shows that the engine still runs
    /// when nothing fails.
    private struct Tally {
        var since: Date
        var refreshes = 0
        var failedRefreshes = 0
        var writes = 0
        var failedWrites = 0
    }

    /// `nil` while stopped.
    private var tally: Tally?

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// the kind of an error only: never a title, an ID or a URL.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "SyncEngine"
    )

    /// - Parameters:
    ///   - provider: reads My Day: `MyDayFeedProvider` in the app.
    ///   - official: reads the tasks due today and overdue, when chosen or
    ///     when My Day breaks: `DueDateProvider` in the app.
    ///   - source: the source chosen in the settings at launch;
    ///     `setSource(_:)` changes it.
    ///   - writer: sends the changes made in the panel: `GraphAPI` in the app.
    ///   - myDay: puts the tasks added in the panel into My Day:
    ///     `SubstrateMyDayService` in the app.
    ///   - store: shows the tasks and the indicator, and holds the changes.
    ///   - isSignedIn: asked on the main actor before each snapshot is
    ///     shown: `AccountStore.isSignedIn` in the app.
    ///   - clock: what the timers wait on. Tests pass one they move by hand.
    ///     Generic rather than `any Clock`, so that its own `Instant` type
    ///     is known where deadlines are computed. The default stops while
    ///     the Mac sleeps: a `ContinuousClock` would end every wait at once
    ///     at the wake, while the network is often not back yet, and trip
    ///     the watchdog for the hours of sleep (step 6.6). The wake has a
    ///     refresh of its own (`Reason.wake`).
    ///   - now: the time of day, on the same time line as `clock` in tests.
    ///   - calendar: gives today's date. The default follows the user's time
    ///     zone when it changes.
    public init<C: Clock<Duration>>(
        provider: any TodayProvider,
        official: any TodayProvider,
        source: TodaySource = .myDay,
        writer: any TaskWriter,
        myDay: any MyDayService,
        store: TodayStore,
        isSignedIn: @escaping @MainActor @Sendable () -> Bool,
        clock: C = SuspendingClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.provider = provider
        self.official = official
        self.source = source
        self.writer = writer
        self.myDay = myDay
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

    /// Starts syncing: a refresh at once, then the timer; and the writes
    /// still queued, then each one the panel adds. The app calls it when
    /// someone is signed in. Does nothing if already started.
    ///
    /// Returns once the refresh has started, not when it ends.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        Self.logger.notice("started")
        tally = Tally(since: now())
        armWatchdog()
        startRun(urgency: .routine)
        watchQueue()
    }

    /// Stops syncing and forgets everything: the app calls it at sign-out.
    /// The refresh under way is cancelled, and nothing it brings back is shown.
    public func stop() async {
        guard isStarted else { return }
        isStarted = false
        Self.logger.notice("stopped")
        tally = nil
        session += 1
        for task in [current?.task, queued, timer, watchdog, afterWrite, queueWatcher, writing, writeRetry?.task] {
            task?.cancel()
        }
        current = nil
        queued = nil
        queuedUrgency = .routine
        timer = nil
        watchdog = nil
        afterWrite = nil
        queueWatcher = nil
        writing = nil
        writesRequested = false
        writeFailures = 0
        writeRetry = nil
        lastMyDayOrder = nil
        isRefreshing = false
        lastSuccess = nil
        failures = 0
        failuresInARow = 0
        lastFailure = nil
        signInRequired = false
        holdUntil = nil
        watchdogTripped = false
        // The fallback lasts for the session: the next one tries My Day first.
        policy = FallbackPolicy()
        await publishStatus()
    }

    /// The person chose where today's tasks come from (the settings, §3.3).
    /// The next refresh reads it, at once unless the server asked for a
    /// wait (`Retry-After`), whose end the timer waits for. Choosing My Day
    /// tries the feed first, whatever happened to it before.
    ///
    /// Returns without waiting for that refresh, like `networkChanged`.
    public func setSource(_ source: TodaySource) async {
        guard source != self.source else { return }
        self.source = source
        policy = FallbackPolicy()
        Self.logger.notice("source chosen: \(source.rawValue, privacy: .public)")
        guard isStarted, holdUntil.map({ now() >= $0 }) ?? true else { return }
        // A refresh under way reads the other source: one more after it.
        _ = requestRun(urgency: .routine, needsFreshRead: true)
    }

    // MARK: Events

    /// Refreshes now for `reason`, or joins the refresh under way, and
    /// returns when the refresh that covers it has ended. Does nothing
    /// before `start()`, or while the server's `Retry-After` wait runs.
    public func refresh(reason: Reason) async {
        guard isStarted else { return }
        switch reason {
        case .wake: Self.logger.notice("woke from sleep: refreshing")
        case .dayChanged: Self.logger.notice("new day: refreshing")
        case .panelOpened, .write, .requested: break
        }
        if reason == .dayChanged {
            // Greys yesterday's tasks at once, even if no refresh can run.
            await publishToday(currentDay())
            guard isStarted else { return }
        }
        if let holdUntil, now() < holdUntil { return }
        let urgency: ReadUrgency =
            switch reason {
            case .panelOpened, .requested: .now
            case .wake, .dayChanged, .write: .routine
            }
        let run = requestRun(
            urgency: urgency,
            needsFreshRead: reason == .write || reason == .dayChanged || reason == .requested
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
    /// says so; back online, a refresh starts at once, and a write that
    /// waits for the network goes.
    ///
    /// Back online, the engine also forgets what the time without a network
    /// taught it (step 6.6): the backoff of refreshes and writes starts
    /// again from 2 s, since a failure now says something new, where after
    /// ten minutes offline it would wait five; and the watchdog counts from
    /// now, since that time showed as "Offline", not as a stall. A refresh
    /// under way may have left while the network was gone: the return gets
    /// one more after it rather than joining it.
    ///
    /// Returns without waiting for that refresh: the changes come one after
    /// the other from one loop, and the next one must not wait seconds.
    public func networkChanged(isOnline: Bool) async {
        let changed = isOnline != self.isOnline
        let returned = isOnline && !self.isOnline
        self.isOnline = isOnline
        guard isStarted else { return }
        if changed {
            Self.logger.notice("\(isOnline ? "network back" : "network lost", privacy: .public)")
        }
        if returned {
            failures = 0
            writeFailures = 0
            watchdogTripped = false
            armWatchdog()
            if holdUntil.map({ now() >= $0 }) ?? true {
                _ = requestRun(urgency: .routine, needsFreshRead: true)
            }
            endOfflineWriteWait()
        }
        await publishStatus()
    }

    /// A write reached Microsoft: refresh 1.5 s later (§4.5), so that the
    /// panel shows what the server made of it. Writes close together make
    /// one refresh, 1.5 s after the last.
    func writeSucceeded() {
        refreshAfterWrite(in: Self.refreshDelayAfterWrite)
    }

    /// A refresh for a write, `delay` from now, in place of one already
    /// planned: a later one reads everything the earlier one would have.
    private func refreshAfterWrite(in delay: Duration) {
        guard isStarted else { return }
        afterWrite?.cancel()
        let sleep = sleeper(for: delay)
        afterWrite = Task {
            do { try await sleep() } catch { return }
            await self.refresh(reason: .write)
        }
    }

    // MARK: Runs

    /// The refresh that will answer a request: the one under way, one more
    /// after it, or a new one.
    private func requestRun(urgency: ReadUrgency, needsFreshRead: Bool) -> Task<Void, Never> {
        // A refresh already waits for the one under way: it is newer than
        // anything this request needs.
        if let queued {
            queuedUrgency = max(queuedUrgency, urgency)
            return queued
        }
        guard let current else { return startRun(urgency: urgency) }
        // A request more urgent than the refresh under way (the panel
        // opening, the person asking) may read the slow part that one skips.
        guard needsFreshRead || urgency > current.urgency else { return current.task }
        queuedUrgency = urgency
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
        let urgency = queuedUrgency
        queued = nil
        queuedUrgency = .routine
        await startRun(urgency: urgency).value
    }

    @discardableResult
    private func startRun(urgency: ReadUrgency) -> Task<Void, Never> {
        // The timer is set again when this refresh ends.
        timer?.cancel()
        timer = nil
        lastRunID += 1
        let id = lastRunID
        let session = session
        let task = Task { await self.perform(id: id, urgency: urgency, session: session) }
        current = (id, task, urgency)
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

    private func perform(id: Int, urgency: ReadUrgency, session: Int) async {
        let day = currentDay()
        await publishToday(day)
        guard session == self.session else { return }
        isRefreshing = true
        await publishStatus()
        guard session == self.session else { return }

        let outcome = await read(day, urgency: urgency, run: id, session: session)
        guard session == self.session else { return }
        isRefreshing = false
        let nextTry: Duration?
        switch outcome {
        case .delivered:
            nextTry = pollInterval
            countAndSummarize { $0.refreshes += 1 }
        case .failed(let error):
            nextTry = recordFailure(error)
            countAndSummarize { $0.failedRefreshes += 1 }
        case .nothing:
            // Signed out on the main actor (`stop()` follows), or a stream
            // that broke its promise: poll as usual either way.
            nextTry = pollInterval
        }
        await publishStatus()
        guard session == self.session else { return }
        // Only now is this refresh over, its state on screen: whoever waits
        // for it (`settled()`) sees the indicator as it ended. The timer
        // comes after, so that it can never fire into a refresh that is
        // ending and join it, instead of starting the next one.
        if current?.id == id {
            current = nil
        }
        if let nextTry {
            scheduleTimer(after: nextTry)
        }
    }

    /// Reads today's tasks from the source of the moment and shows each
    /// snapshot (§4.4, step 6.2): the official source when the person chose
    /// it or while the fallback lasts; otherwise My Day, then the official
    /// source in the same refresh when the feed's failure calls for it.
    private func read(_ day: LocalDay, urgency: ReadUrgency, run: Int, session: Int) async -> Outcome {
        func reading(_ provider: any TodayProvider, as source: TodaySnapshot.Source) async -> Outcome {
            await show(provider, as: source, day: day, urgency: urgency, run: run, session: session)
        }
        /// The feed failed in a way that only Graph's answer explains: the
        /// official source is read in the same refresh. If Graph answers,
        /// only the undocumented API failed: its tasks show at once, with
        /// the banner, and the failure counts toward the switch like one a
        /// retry will not fix. If Graph fails too, its failure is the
        /// refresh's, and nothing counts.
        func standIn(after error: any Error, because what: String) async -> Outcome {
            let fallback = await reading(official, as: .dueDateFallback)
            guard case .delivered = fallback, session == self.session, source == .myDay else { return fallback }
            let switched = policy.myDayFailed(.structural, at: now())
            Self.logger.error("My Day \(what, privacy: .public)\(switched ? ", three times in a row" : "", privacy: .public): listing tasks by due date (\(AccessCheck.summary(of: error), privacy: .public))")
            return fallback
        }
        if source == .dueDate {
            return await reading(official, as: .dueDate)
        }
        let plan = policy.read(at: now())
        if plan == .official {
            return await reading(official, as: .dueDateFallback)
        }

        let outcome = await reading(provider, as: .myDay)
        // Stopped, or the person chose the other source meanwhile (a new
        // policy, a refresh queued): this read says nothing about either.
        guard session == self.session, source == .myDay else { return outcome }
        guard case .failed(let error) = outcome else {
            if case .delivered = outcome {
                if plan == .probe {
                    Self.logger.notice("My Day works again: back to My Day")
                }
                policy.myDayWorked()
            }
            return outcome
        }
        let kind = RetryPolicy.classify(error)
        switch (plan, kind) {
        case (_, .cancelled):
            return outcome
        case (.probe, _):
            _ = policy.myDayFailed(kind, at: now())
            Self.logger.notice("My Day still unavailable: \(AccessCheck.summary(of: error), privacy: .public)")
            return await reading(official, as: .dueDateFallback)
        case (_, .structural):
            guard policy.myDayFailed(kind, at: now()) else { return outcome }
            Self.logger.error("My Day failed three times in a row: listing tasks by due date (\(AccessCheck.summary(of: error), privacy: .public))")
            return await reading(official, as: .dueDateFallback)
        case (_, .auth):
            // Microsoft refused the feed's sign-in. If Graph accepts its
            // own, only the undocumented API is refused (a consent, §4.3).
            // If Graph refuses too, the account needs a sign-in, and
            // Graph's error says so.
            return await standIn(after: error, because: "refused its sign-in, Graph did not")
        case (_, .transient) where isOnline && RetryPolicy.isUnreachableHost(error):
            // The feed's host cannot be reached at all, on a Mac that says
            // it is online (step 6.6): a host blocked on the Mac or on its
            // network, or one Microsoft took away. If Graph answers, the
            // network is fine and My Day alone is out of reach. If Graph
            // fails too, it is the network, and its error says so.
            return await standIn(after: error, because: "out of reach, Graph is not")
        case (_, .transient):
            return outcome
        }
    }

    /// Reads `provider`'s snapshots to the end and shows each one, labelled
    /// `source`. The first one makes the refresh a success: the provider
    /// throws only before it (`TodayProvider`), and the rest of the stream
    /// is the slow part, which the indicator does not wait for.
    private func show(
        _ provider: any TodayProvider,
        as source: TodaySnapshot.Source,
        day: LocalDay,
        urgency: ReadUrgency,
        run: Int,
        session: Int
    ) async -> Outcome {
        var delivered = false
        do {
            for try await snapshot in provider.snapshots(for: day, urgency: urgency) {
                guard session == self.session, await deliver(snapshot.labelled(source), run: run), session == self.session else {
                    return delivered ? .delivered : .nothing
                }
                if !delivered {
                    delivered = true
                    // Debug level: not kept by macOS, seen in a live
                    // `log stream --level debug` only. A count, no title.
                    Self.logger.debug("refresh ok: \(snapshot.tasks.count, privacy: .public) tasks from \(source.rawValue, privacy: .public)")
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
        if isPanelVisible { return Self.pollIntervalWhileVisible }
        return readsOfficialSource ? Self.officialPollIntervalWhileHidden : Self.pollIntervalWhileHidden
    }

    /// Whether the refreshes read the official source rather than My Day:
    /// chosen, or while the fallback lasts.
    private var readsOfficialSource: Bool {
        source == .dueDate || policy.isFallingBack
    }

    private func recordSuccess() {
        // The failures were logged one by one: this says they ended.
        if failuresInARow > 0 {
            Self.logger.notice("refresh works again, after \(self.failuresInARow, privacy: .public) failures")
        } else if signInRequired {
            Self.logger.notice("refresh works again, after a sign-in was required")
        }
        isRefreshing = false
        lastSuccess = now()
        failures = 0
        failuresInARow = 0
        lastFailure = nil
        signInRequired = false
        holdUntil = nil
        watchdogTripped = false
        armWatchdog()
        // Microsoft answers: a write waiting for the network, or for a
        // sign-in, may go now.
        endOfflineWriteWait()
        sendWrites()
    }

    /// Notes what a failed refresh means for the indicator and the next
    /// try, and returns when that try comes: `nil` when only an event tries
    /// again (a sign-in is needed).
    private func recordFailure(_ error: any Error) -> Duration? {
        let kind = RetryPolicy.classify(error)
        switch kind {
        case .cancelled:
            // Abandoned work, not a failure: poll as usual.
            return pollInterval
        case .auth:
            signInRequired = true
            Self.logger.notice("refresh refused, sign-in required: \(AccessCheck.summary(of: error), privacy: .public)")
            return nil
        case .transient, .structural:
            failures += 1
            failuresInARow += 1
            let delay = RetryPolicy.delay(after: kind, failures: failures) ?? RetryPolicy.backoff(afterFailures: failures)
            if case .transient(let retryAfter?) = kind {
                holdUntil = now().addingTimeInterval(retryAfter / .seconds(1))
            } else {
                holdUntil = nil
            }
            lastFailure = (RetryPolicy.isOffline(error), now().addingTimeInterval(delay / .seconds(1)))
            Self.logger.error("refresh failed (\(self.failuresInARow, privacy: .public) in a row): \(AccessCheck.summary(of: error), privacy: .public)")
            return delay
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
        _ = requestRun(urgency: .routine, needsFreshRead: false)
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

    /// Counts one outcome with `count`, and writes the summary of the last
    /// hour or so to the log when it is due: about once an hour while the
    /// engine refreshes, at the first outcome after a longer quiet.
    private func countAndSummarize(_ count: (inout Tally) -> Void) {
        guard var tally else { return }
        count(&tally)
        let elapsed = now().timeIntervalSince(tally.since)
        guard elapsed >= Self.summaryInterval || elapsed < 0 else {
            self.tally = tally
            return
        }
        let lastSuccess = lastSuccess.map { "\(Int(now().timeIntervalSince($0))) s ago" } ?? "none yet"
        Self.logger.notice("""
            in \(Int(elapsed / 60), privacy: .public) min: \
            \(tally.refreshes, privacy: .public) refreshes, \(tally.failedRefreshes, privacy: .public) failed; \
            \(tally.writes, privacy: .public) writes, \(tally.failedWrites, privacy: .public) failed; \
            last success \(lastSuccess, privacy: .public)
            """)
        self.tally = Tally(since: now())
    }

    // MARK: Writes

    /// Starts the writes now, then again each time the panel queues an
    /// operation. `Observations` (macOS 26) gives the value now, then again
    /// after each change, on the main actor where the store changes it.
    private func watchQueue() {
        let store = store
        queueWatcher = Task {
            for await _ in Observations({ @MainActor in store.operationsAdded }) {
                guard !Task.isCancelled else { return }
                self.sendWrites()
            }
        }
    }

    /// Starts the write loop, unless it runs already (it then looks at the
    /// queue again before it ends) or a failed write waits.
    private func sendWrites() {
        guard isStarted, writeRetry == nil else { return }
        guard writing == nil else {
            writesRequested = true
            return
        }
        let session = session
        writing = Task { await self.runWrites(session: session) }
    }

    /// Sends the queued operations one at a time, oldest first, until the
    /// queue is empty or a write must wait.
    private func runWrites(session: Int) async {
        let store = store
        while session == self.session {
            writesRequested = false
            let next = await MainActor.run { store.nextOperationToSend() }
            guard session == self.session else { return }
            guard var operation = next else {
                // Writes were asked for while the store was asked: ask again.
                if writesRequested { continue }
                writing = nil
                return
            }
            if now().timeIntervalSince(operation.date) >= Self.operationLifetime {
                Self.logger.error("write older than 24 hours, dropped unsent")
                await MainActor.run { store.expireSending(operation.id) }
                continue
            }
            let error = await send(&operation)
            guard session == self.session else { return }
            guard await handle(error, of: operation) else {
                writing = nil
                // Asked for while the failure was handled: a new change, or
                // a refresh that worked. After a refusal that only a sign-in
                // fixes, that is worth one more try; a write that waits
                // after another failure keeps waiting (`sendWrites()`).
                if writesRequested {
                    sendWrites()
                }
                return
            }
        }
    }

    /// Sends one operation. Returns the error, `nil` when it is done.
    ///
    /// `inout`: a create whose first step works comes back with the task
    /// Graph made, which the store learns at once (`recordCreated`), so
    /// that whatever happens to the second step, the task is not created
    /// again.
    private func send(_ operation: inout PendingOperation) async -> (any Error)? {
        do {
            switch operation.change {
            case .complete(let taskID, let listID):
                try await writer.setCompleted(true, taskID: taskID, listID: listID)
            case .uncomplete(let taskID, let listID):
                try await writer.setCompleted(false, taskID: taskID, listID: listID)
            case .create(let localID, let title, let listID, let created):
                let address: TaskAddress
                if let created {
                    // An earlier try created it: My Day is what is left.
                    address = created
                } else {
                    address = try await createTask(of: operation, title: title, inList: listID)
                    operation.change = .create(localID: localID, title: title, listID: listID, created: address)
                    let store = store
                    let id = operation.id
                    await MainActor.run { store.recordCreated(id, as: address) }
                    // Stopped meanwhile (a sign-out): the second step waits
                    // for the next start, if the store still holds it.
                    try Task.checkCancellation()
                }
                try await makeTodays(address)
            case .addToMyDay(let taskID, let listID):
                try await addToMyDay(TaskAddress(taskID: taskID, listID: listID))
            }
            return nil
        } catch {
            return error
        }
    }

    /// The first step of a create: the task Graph made for `operation`, in
    /// the list `listID` it was added for (`nil`: the default list).
    ///
    /// Each `POST` makes a task, and one whose answer was lost may have
    /// made it all the same (§4.6). So the store writes down that a task may
    /// exist from now on before the request leaves
    /// (`PendingOperation.maybeCreatedSince`), and keeps it unless the
    /// failure proves the request was not carried out
    /// (`RetryPolicy.mayHaveBeenApplied(_:)`). A try that finds it set asks
    /// Graph for the task first, and creates one only if there is none.
    private func createTask(of operation: PendingOperation, title: String, inList listID: String?) async throws -> TaskAddress {
        if let since = operation.maybeCreatedSince {
            Self.logger.notice("a create may have reached Graph: looking for its task first")
            if let found = try await writer.findTask(
                title: title,
                createdSince: since.addingTimeInterval(-Self.createLookupMargin),
                inList: listID
            ) {
                Self.logger.notice("the task was created: not created again")
                return found
            }
            // None: no earlier request made it. The mark stays as it is:
            // it is older than this request, so it covers this one too.
            return try await writer.createTask(title: title, inList: listID)
        }
        let store = store
        let id = operation.id
        let sentAt = now()
        await MainActor.run { store.recordCreateAttempt(id, at: sentAt) }
        do {
            return try await writer.createTask(title: title, inList: listID)
        } catch {
            if !RetryPolicy.mayHaveBeenApplied(error) {
                // The request never reached Graph: the next try need not look.
                await MainActor.run { store.recordCreateAttempt(id, at: nil) }
            }
            throw error
        }
    }

    /// The second step of a create: the task at `address` becomes one of
    /// today's, the way the panel lists them at the moment of sending. Put
    /// into My Day; or, while the panel lists tasks by due date, given today
    /// as its due date (§4.4, step 6.2): My Day is not shown then, and may
    /// be what broke. Before any snapshot, the source the engine reads says.
    ///
    /// Decided at each try: a task whose second step failed in My Day, and
    /// that the fallback now lists, gets the due date at its retry.
    private func makeTodays(_ address: TaskAddress) async throws {
        let store = store
        let shown = await MainActor.run { store.snapshot?.source }
        guard shown?.isMyDay ?? !readsOfficialSource else {
            try await writer.setDueDay(currentDay(), taskID: address.taskID, listID: address.listID)
            return
        }
        try await addToMyDay(address)
    }

    /// Puts the task at `address` into My Day, today at the moment of
    /// sending (an add made before midnight and sent after goes to the new
    /// day), above every task My Day has (decision 27).
    private func addToMyDay(_ address: TaskAddress) async throws {
        let day = currentDay()
        let store = store
        let top = await MainActor.run { store.topMyDayOrder(on: day) }
        let written = lastMyDayOrder?.day == day ? lastMyDayOrder?.order : nil
        let order = Self.myDayOrder(above: [top, written].compactMap { $0 }, now: now())
        let session = session
        try await myDay.setMyDay(day, order: order, taskID: address.taskID, listID: address.listID)
        if session == self.session {
            lastMyDayOrder = (day, order)
        }
    }

    /// The `CommittedOrder` that puts a task above the orders `orders`: an
    /// hour above the largest, or an hour from `now` when there is none
    /// (decision 27). My Day lists larger values first (S4).
    static func myDayOrder(above orders: [Date], now: Date) -> Date {
        (orders.max() ?? now).addingTimeInterval(myDayOrderStep)
    }

    /// Does what the answer to `operation` calls for (§4.6, and the type's
    /// description). Returns whether the next operation may go now.
    private func handle(_ error: (any Error)?, of operation: PendingOperation) async -> Bool {
        let store = store
        guard let error else {
            writeFailures = 0
            // The kind of change only: no title, no ID.
            Self.logger.notice("write done: \(operation.change.kind, privacy: .public)")
            countAndSummarize { $0.writes += 1 }
            if let update = operation.taskUpdate {
                // Both keep tasks between reads; each ignores a task it
                // never showed.
                await provider.apply(update, toTask: operation.taskID)
                await official.apply(update, toTask: operation.taskID)
            }
            await settle(operation)
            writeSucceeded()
            return true
        }
        if let error = error as? APIError, case .status(404, _, _) = error, operation.changesExistingTask {
            // Deleted on another device, or moved to another list, which
            // changes its ID (G6). The row stays as the person left it
            // until the refresh, at once, that no longer has the task.
            writeFailures = 0
            Self.logger.notice("write dropped, its task is gone: \(operation.change.kind, privacy: .public)")
            countAndSummarize { $0.writes += 1 }
            await provider.apply(.deleted, toTask: operation.taskID)
            await official.apply(.deleted, toTask: operation.taskID)
            await settle(operation)
            refreshAfterWrite(in: .zero)
            return true
        }
        let kind = RetryPolicy.classify(error)
        switch kind {
        case .structural:
            writeFailures = 0
            Self.logger.error("write refused, shown on its row: \(operation.change.kind, privacy: .public), \(AccessCheck.summary(of: error), privacy: .public)")
            countAndSummarize { $0.failedWrites += 1 }
            await MainActor.run { store.refuseSending(operation.id) }
            return true
        case .transient:
            writeFailures += 1
            await MainActor.run { store.requeueSending(operation.id) }
            let delay = RetryPolicy.delay(after: kind, failures: writeFailures) ?? RetryPolicy.backoff(afterFailures: writeFailures)
            scheduleWriteRetry(in: delay, offline: RetryPolicy.isOffline(error))
            Self.logger.error("write failed (\(self.writeFailures, privacy: .public) in a row): \(operation.change.kind, privacy: .public), \(AccessCheck.summary(of: error), privacy: .public)")
            countAndSummarize { $0.failedWrites += 1 }
            return false
        case .auth:
            // No timer: an event that refreshes (the panel opening, a wake,
            // the network) tries again, and so does a new change.
            await MainActor.run { store.requeueSending(operation.id) }
            signInRequired = true
            Self.logger.notice("write refused, sign-in required: \(operation.change.kind, privacy: .public), \(AccessCheck.summary(of: error), privacy: .public)")
            countAndSummarize { $0.failedWrites += 1 }
            await publishStatus()
            return false
        case .cancelled:
            await MainActor.run { store.requeueSending(operation.id) }
            return false
        }
    }

    /// Hands the operation Microsoft answered for good back to the store,
    /// which shows it until a refresh started after now brings a snapshot.
    private func settle(_ operation: PendingOperation) async {
        let store = store
        // The refreshes started so far may have read before the answer.
        let lastRefresh = lastRunID
        await MainActor.run { store.settleSending(operation.id, lastRefresh: lastRefresh) }
    }

    private func scheduleWriteRetry(in delay: Duration, offline: Bool) {
        writeRetry?.task.cancel()
        let sleep = sleeper(for: delay)
        let session = session
        let task = Task {
            do { try await sleep() } catch { return }
            self.writeRetryFired(session: session)
        }
        writeRetry = (task, offline)
    }

    private func writeRetryFired(session: Int) {
        // Cancelled by `endOfflineWriteWait()` after its wait ended: that
        // one has started the writes already.
        guard session == self.session, !Task.isCancelled else { return }
        writeRetry = nil
        sendWrites()
    }

    /// The network works again: a write that failed for lack of it goes now.
    private func endOfflineWriteWait() {
        guard let writeRetry, writeRetry.offline else { return }
        writeRetry.task.cancel()
        self.writeRetry = nil
        sendWrites()
    }

    /// Whether a failed write waits for its next try. Read by tests, which
    /// must not move the clock before the wait is set.
    var isWaitingToWrite: Bool {
        writeRetry != nil
    }

    /// Whether the write loop runs. Read by tests: once it has ended, the
    /// refresh after the last write is planned, and the clock may move.
    var isWriting: Bool {
        writing != nil
    }

    // MARK: Waits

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

    /// Shows `snapshot`, the answer of the refresh numbered `run`, unless the
    /// account signed out meanwhile. Checked on the main actor, where
    /// `AccountStore` changes its state: a sign-out that has begun is always
    /// seen.
    ///
    /// The writes Microsoft confirmed before that refresh started are in
    /// the snapshot: the store stops applying them, in the same turn of the
    /// main actor, so the panel never draws one without the other.
    private func deliver(_ snapshot: TodaySnapshot, run: Int) async -> Bool {
        await MainActor.run { [store, isSignedIn] in
            guard isSignedIn() else { return false }
            store.show(snapshot)
            store.clearSettled(before: run)
            return true
        }
    }
}

extension PendingOperation {
    /// What this operation, once confirmed, changed in its task, for the
    /// provider (`TodayProvider.apply(_:toTask:)`).
    var taskUpdate: TaskUpdate? {
        switch change {
        case .complete: .setCompleted(true)
        case .uncomplete: .setCompleted(false)
        case .create, .addToMyDay: nil
        }
    }
}
