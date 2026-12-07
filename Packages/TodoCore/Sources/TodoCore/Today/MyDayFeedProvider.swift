import Foundation
import os

/// Today's tasks in Mode A: the My Day of To Do, plus the tasks due today that
/// the official apps show in it (PLAN.md §4.4, decisions 24 and 29).
///
/// A refresh does, in order:
///
/// 1. **The feed** (`MyDayService`), one fast request. It defines the day: if
///    it fails, the refresh fails, and nothing else is asked.
/// 2. **The lists**, from Graph, when the ones in memory are older than six
///    hours or a task names a list they do not have. They give each task its
///    list's name. A failure leaves the names out; it does not fail the refresh.
/// 3. **A first snapshot**: the feed, plus the tasks due today from the last
///    sweep of the same day, in the order of the official apps.
/// 4. **The sweep for tasks due today**, when it is due: every list but the
///    flagged emails, two at a time (`DueTaskSweep`), a few seconds. Open
///    and completed tasks: the official apps keep a task due today among My
///    Day's completed tasks once it is ticked (S10). It runs
///    every five minutes, when the panel opens unless the last try is less
///    than a minute old, and when the person asks for a refresh unless the
///    last try failed less than a minute ago (`ReadUrgency`). If it
///    succeeds, **a second snapshot** follows; if it fails, the last result
///    stays, and the next try comes a minute later at the earliest.
///
/// The feed thus never waits for the sweep (§4.4: the sweep gives way to the
/// feed): a task added to My Day on the phone shows as soon as the feed has it.
///
/// Between two sweeps, the tasks due today are those of the last one, with
/// the app's own writes applied over them (`apply(_:toTask:)`): a task due
/// today ticked in the panel shows ticked, not as the last sweep saw it.
///
/// An actor, because it keeps state between refreshes: the lists, the last
/// sweep and when it ran. Run one refresh at a time (`TodayProvider`).
public actor MyDayFeedProvider: TodayProvider {
    /// Lists are read again after this long (§4.4), or sooner when a task
    /// names a list the app does not know.
    static let listsMaximumAge: TimeInterval = 6 * 60 * 60
    /// The sweep runs again once its last result is this old (decision 29).
    static let sweepInterval: TimeInterval = 5 * 60
    /// No sweep starts sooner than this after the last one started, even when
    /// the panel opens (§4.4), nor after one that failed, even when the
    /// person asks. It is also the longest wait `Retry-After` can ask for
    /// (`RetryPolicy.maximumRetryAfter`), so a throttled sweep never comes
    /// back too early.
    static let sweepMinimumInterval: TimeInterval = 60

    private let myDay: any MyDayService
    private let graph: GraphAPI
    private let sweep: DueTaskSweep
    private let now: @Sendable () -> Date

    /// The "Include tasks due today" setting (§3.3), on by default. Off, the
    /// snapshots hold My Day only and Graph is not swept.
    public private(set) var includesDueTasks: Bool

    /// Every list of the account, in Graph's order; empty until a read works.
    private var lists: [TaskList] = []
    private var listsReadAt: Date?
    /// List IDs that tasks named and the last read of the lists did not
    /// return: a list shared with the account, or deleted since. Reading the
    /// lists again at each refresh would not bring them, so they wait for the
    /// six-hour read like everything else.
    private var listIDsMissingAfterRead: Set<String> = []

    /// The last successful sweep: the tasks due on `day`, open and completed,
    /// the ones in My Day included (they are dropped when the snapshot is
    /// made).
    private var lastSweep: (day: LocalDay, tasks: [TodoTask], at: Date)?
    /// When the last sweep started, whatever came of it.
    private var lastSweepStart: (day: LocalDay, at: Date)?
    /// What the app's writes changed, by task ID, and when Microsoft
    /// confirmed it. Applied over the result of every sweep that started
    /// before that moment, which may not have seen the change; a sweep that
    /// starts later replaces it.
    private var updates: [String: (update: TaskUpdate, at: Date)] = [:]

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// the kind of an error only: never a title, an ID or a URL.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "MyDayFeedProvider"
    )

    /// - Parameters:
    ///   - myDay: reads My Day: `SubstrateMyDayService` in the app.
    ///   - graph: reads the lists and sweeps them for tasks due today.
    ///   - includesDueTasks: the setting "Include tasks due today".
    ///   - now: the clock that dates the lists and the sweeps. Tests pass one
    ///     they can move forward.
    public init(
        myDay: any MyDayService,
        graph: GraphAPI,
        includesDueTasks: Bool = true,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.myDay = myDay
        self.graph = graph
        sweep = DueTaskSweep(graph: graph)
        self.includesDueTasks = includesDueTasks
        self.now = now
    }

    /// Turns the tasks due today on or off. Off, the last sweep is forgotten;
    /// back on, the next refresh sweeps at once.
    public func setIncludesDueTasks(_ include: Bool) {
        includesDueTasks = include
        if !include {
            lastSweep = nil
            lastSweepStart = nil
            updates = [:]
        }
    }

    /// A write of the app changed the task `taskID`: the tasks due today
    /// kept from the last sweep show the change until the next sweep, which
    /// reads them again (§4.4). A task due today that is ticked thus moves
    /// to the completed ones at once, where the next sweep finds it too.
    /// Tasks of My Day need nothing: the feed is read at every refresh.
    public func apply(_ update: TaskUpdate, toTask taskID: String) {
        guard includesDueTasks else { return }
        updates[taskID] = (update, now())
    }

    // MARK: Refresh

    /// One snapshot, or two when the sweep runs: see the type's description.
    // `nonisolated`: the protocol asks for a plain function. It only starts
    // the work, which runs on the actor in a task of its own.
    public nonisolated func snapshots(for day: LocalDay, urgency: ReadUrgency) -> AsyncThrowingStream<TodaySnapshot, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: TodaySnapshot.self)
        let work = Task {
            do {
                try await self.refresh(day, urgency: urgency, into: continuation)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        // The reader stopped listening (its task was cancelled): stop reading.
        continuation.onTermination = { _ in work.cancel() }
        return stream
    }

    private func refresh(
        _ day: LocalDay,
        urgency: ReadUrgency,
        into output: AsyncThrowingStream<TodaySnapshot, any Error>.Continuation
    ) async throws {
        let feed = try await myDay.tasks(for: day)
        let fetchedAt = now()

        await readListsIfNeeded(for: Set(feed.map(\.listID)))
        let kept = lastSweep?.day == day ? applyingUpdates(to: lastSweep?.tasks ?? []) : []
        output.yield(snapshot(of: day, feed: feed, due: kept, fetchedAt: fetchedAt))

        // A cancelled refresh starts no sweep.
        try Task.checkCancellation()
        guard sweepIsDue(on: day, urgency: urgency),
              let due = await sweepDueTasks(on: day)
        else { return }
        output.yield(snapshot(of: day, feed: feed, due: due, fetchedAt: fetchedAt))
    }

    /// The feed and the tasks due today, made into one snapshot.
    private func snapshot(of day: LocalDay, feed: [TodoTask], due: [TodoTask], fetchedAt: Date) -> TodaySnapshot {
        // A task of My Day that is also due today is shown once, as My Day
        // has it: with its place in My Day's order.
        let inFeed = Set(feed.map(\.id))
        let tasks = Self.ordered(feed + due.filter { !inFeed.contains($0.id) })
        let listIDs = Set(tasks.map(\.listID))
        return TodaySnapshot(
            day: day,
            tasks: tasks,
            lists: lists.filter { listIDs.contains($0.id) },
            source: .myDay,
            fetchedAt: fetchedAt
        )
    }

    // MARK: Order

    /// The order of the official apps (§4.4, S4, S10): open tasks with a
    /// My Day order, larger first; then open tasks without one, the tasks
    /// due today among them, oldest first; then the completed tasks.
    ///
    /// "Oldest first" fits the one case seen in M0 (E12) and is not settled.
    /// A task whose creation date is unknown comes after the dated ones. The
    /// completed tasks keep the order they came in: the feed's own, the only
    /// one known for them. Equal keys keep the order they came in too.
    static func ordered(_ tasks: [TodoTask]) -> [TodoTask] {
        // `sorted(by:)` does not promise to keep equal elements in their
        // order, so each task's position breaks ties.
        let placed = tasks.enumerated().map { (position: $0.offset, task: $0.element) }
        let open = placed.filter { !$0.task.isCompleted }
        let completed = placed.filter(\.task.isCompleted)

        let inMyDayOrder = open
            .compactMap { item in item.task.myDayOrder.map { (order: $0, item: item) } }
            .sorted { lhs, rhs in
                lhs.order != rhs.order ? lhs.order > rhs.order : lhs.item.position < rhs.item.position
            }
            .map(\.item)
        let oldestFirst = open
            .filter { $0.task.myDayOrder == nil }
            .sorted { lhs, rhs in
                switch (lhs.task.createdAt, rhs.task.createdAt) {
                case let (left?, right?) where left != right: left < right
                case (.some, nil): true
                case (nil, .some): false
                default: lhs.position < rhs.position
                }
            }
        return (inMyDayOrder + oldestFirst + completed).map(\.task)
    }

    // MARK: Lists

    /// Reads the lists when they are older than six hours, or when `listIDs`
    /// holds one they do not have and that the last read did not miss.
    private func readListsIfNeeded(for listIDs: Set<String>) async {
        let unknown = listIDs
            .subtracting(lists.map(\.id))
            .subtracting(listIDsMissingAfterRead)
        guard !isRecent(listsReadAt, within: Self.listsMaximumAge) || !unknown.isEmpty else { return }
        do {
            let read = try await graph.lists().map(TaskList.init(graph:))
            lists = read
            listsReadAt = now()
            listIDsMissingAfterRead = listIDs.subtracting(read.map(\.id))
        } catch {
            // The names are a detail: the tasks show without them, and the
            // next refresh tries again.
            Self.logger.error("lists failed: \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }

    // MARK: Sweep

    private func sweepIsDue(on day: LocalDay, urgency: ReadUrgency) -> Bool {
        guard includesDueTasks,
              // Without the lists, there is nothing to sweep yet.
              listsReadAt != nil
        else { return false }
        if let start = lastSweepStart, start.day == day, isRecent(start.at, within: Self.sweepMinimumInterval) {
            // Less than a minute ago: only the person's request sweeps
            // again, and only after a sweep that worked, which ended after
            // it started. One that failed may have been asked to wait.
            guard urgency == .requested, let lastSweep, lastSweep.day == day, lastSweep.at >= start.at else {
                return false
            }
            return true
        }
        guard let lastSweep, lastSweep.day == day else { return true }
        return urgency >= .panelOpened || !isRecent(lastSweep.at, within: Self.sweepInterval)
    }

    /// The tasks due on `day`, open and completed, with the writes confirmed
    /// since the sweep started applied over them; `nil` when the sweep
    /// failed or the setting was turned off meanwhile.
    private func sweepDueTasks(on day: LocalDay) async -> [TodoTask]? {
        let start = now()
        lastSweepStart = (day, start)
        let window = DueTaskSweep.window(dueOn: day)
        // Whether the official apps show flagged emails due today is not
        // known (§4.4): the app leaves that list out.
        let swept = lists.filter { $0.wellKnown != .flaggedEmails }
        do {
            let found = try await sweep.tasks(in: swept, dueFrom: window.from, dueTo: window.to, includingCompleted: true)
            guard includesDueTasks else { return nil }
            // The server's filter already did this. Checked again so that
            // the panel follows the app's own reading of a due day (decision
            // 31), whatever the filter does at the edges of the window.
            let due = found.filter { $0.dueDay == day }
            lastSweep = (day, due, now())
            // This sweep saw the writes confirmed before it started. A write
            // confirmed while it ran may have come too late for its list.
            updates = updates.filter { $0.value.at >= start }
            return applyingUpdates(to: due)
        } catch {
            if RetryPolicy.classify(error) != .cancelled {
                Self.logger.error("due-today sweep failed: \(AccessCheck.summary(of: error), privacy: .public)")
            }
            return nil
        }
    }

    /// `tasks` with the app's writes applied: a task ticked or unticked
    /// takes its new state, a deleted one is left out.
    private func applyingUpdates(to tasks: [TodoTask]) -> [TodoTask] {
        guard !updates.isEmpty else { return tasks }
        return tasks.compactMap { task in
            switch updates[task.id]?.update {
            case nil:
                return task
            case .setCompleted(let isCompleted):
                var task = task
                task.isCompleted = isCompleted
                return task
            case .deleted:
                return nil
            }
        }
    }

    // MARK: Helpers

    /// Whether `date` is less than `interval` ago. A date in the future (the
    /// clock was set back) is not recent, so nothing waits for it.
    private func isRecent(_ date: Date?, within interval: TimeInterval) -> Bool {
        guard let date else { return false }
        return (0..<interval).contains(now().timeIntervalSince(date))
    }
}
