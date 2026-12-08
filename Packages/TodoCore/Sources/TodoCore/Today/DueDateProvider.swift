import Foundation

/// Today's tasks from the official API alone (PLAN.md §4.4, Mode B): the open
/// tasks due today or earlier, in every list.
///
/// The fallback when My Day cannot be read (`FallbackPolicy`), and the
/// source the person can choose in the settings ("Due today and overdue").
/// It knows nothing of My Day, and uses Graph only.
///
/// A refresh reads the lists, then sweeps them all but the flagged emails,
/// two at a time (`DueTaskSweep`, decision 29), for the open tasks due from
/// 2000-01-01 to today. The lower bound keeps out the tasks without a due
/// date (G11). One snapshot, once the sweep is done: there is no fast part,
/// so the sequence throws when the lists or any list fail, and the engine
/// keeps the snapshot it has.
///
/// **Tasks completed today** (§4.4). Graph is asked for open tasks only, so
/// a task ticked in the panel would leave it at the next refresh. The
/// provider remembers the tasks the app ticked (`apply(_:toTask:)`), and
/// lists them as completed for the rest of the day, unless a later read
/// finds them open again (unticked on the phone). A change confirmed while a
/// sweep ran wins over what that sweep read. A quit does not lose them: the
/// app hands the provider the snapshot the last session saved
/// (`init(graph:remembering:now:)`), whose completed tasks are those ticked
/// on this Mac. Tasks ticked on another device do not show.
///
/// An actor, because it keeps state between refreshes: the last result and
/// the app's writes. Run one refresh at a time (`TodayProvider`).
public actor DueDateProvider: TodayProvider {
    /// The earliest `dueDateTime` asked for, 2000-01-01T00:00:00Z: early
    /// enough for any real task, and a lower bound, without which Graph also
    /// returns the tasks that have no due date (G11).
    static let earliestDueDate = Date(timeIntervalSince1970: 946_684_800)

    private let graph: GraphAPI
    private let sweep: DueTaskSweep
    private let now: @Sendable () -> Date

    /// The tasks the last refresh showed, by ID, and their day: where a
    /// write finds the task it changed.
    private var shown: (day: LocalDay, tasks: [String: TodoTask])?
    /// What the app's writes made of a task, by ID, and when Microsoft
    /// confirmed it: the task as it is now, or `nil` once deleted. A
    /// completed task stays for the day; the others until a sweep that
    /// started after the write has read the task as the server has it.
    private var changes: [String: (task: TodoTask?, at: Date)] = [:]
    /// The day `changes` belong to: the first refresh of a new day forgets
    /// them.
    private var changesDay: LocalDay?

    /// - Parameters:
    ///   - graph: reads the lists and their tasks.
    ///   - snapshot: the snapshot the last session saved, if any. When it
    ///     lists tasks by due date, its completed tasks were ticked on this
    ///     Mac, and stay for the rest of their day as if ticked in this
    ///     session; a snapshot of My Day teaches nothing here. Given at
    ///     creation, so that it is known before the first refresh.
    ///   - now: the clock that dates the sweeps and the writes. Tests pass
    ///     one they can move forward.
    public init(
        graph: GraphAPI,
        remembering snapshot: TodaySnapshot? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.graph = graph
        sweep = DueTaskSweep(graph: graph)
        self.now = now
        if let snapshot, !snapshot.source.isMyDay {
            shown = (snapshot.day, Dictionary(snapshot.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
            // Dated when that snapshot was read: a read that starts after it
            // and finds one of them open has the last word (the phone
            // unticked it).
            changes = Dictionary(
                snapshot.tasks.filter(\.isCompleted).map { ($0.id, (task: Optional($0), at: snapshot.fetchedAt)) },
                uniquingKeysWith: { first, _ in first }
            )
            changesDay = snapshot.day
        }
    }

    /// A write of the app changed the task `taskID` (§4.6). A tick keeps the
    /// task among the completed ones for the rest of the day; an untick or
    /// a deletion holds until the next sweep reads the task again.
    public func apply(_ update: TaskUpdate, toTask taskID: String) {
        let at = now()
        switch update {
        case .setCompleted(let isCompleted):
            // A task this provider never showed: nothing to keep of it.
            guard var task = changes[taskID]?.task ?? shown?.tasks[taskID] else { return }
            task.isCompleted = isCompleted
            changes[taskID] = (task, at)
        case .deleted:
            changes[taskID] = (nil, at)
        }
    }

    // MARK: Refresh

    /// One snapshot, after the sweep: see the type's description.
    // `nonisolated`: the protocol asks for a plain function. It only starts
    // the work, which runs on the actor in a task of its own.
    public nonisolated func snapshots(for day: LocalDay, urgency: ReadUrgency) -> AsyncThrowingStream<TodaySnapshot, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: TodaySnapshot.self)
        let work = Task {
            do {
                continuation.yield(try await self.refresh(day))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        // The reader stopped listening (its task was cancelled): stop reading.
        continuation.onTermination = { _ in work.cancel() }
        return stream
    }

    private func refresh(_ day: LocalDay) async throws -> TodaySnapshot {
        let start = now()
        // Read at each refresh: one request next to one per list, and a list
        // made on the phone is swept at once.
        let lists = try await graph.lists().map(TaskList.init(graph:))
        // Whether the official apps show flagged emails due today is not
        // known (§4.4): the app leaves that list out, as in Mode A.
        let swept = lists.filter { $0.wellKnown != .flaggedEmails }
        // From 2000 to the last instant decision 31 reads as `day`.
        let found = try await sweep.tasks(
            in: swept,
            dueFrom: Self.earliestDueDate,
            dueTo: DueTaskSweep.window(dueOn: day).to,
            includingCompleted: false
        )
        let fetchedAt = now()

        // The server's filter already did this. Checked again so that the
        // panel follows the app's own reading of a due day (decision 31),
        // whatever the filter does at the edges of the window.
        let due = found.filter { task in
            guard !task.isCompleted, let dueDay = task.dueDay else { return false }
            return dueDay <= day
        }
        if changesDay != day {
            // Yesterday's ticks are not today's.
            changes = [:]
            changesDay = day
        }
        let tasks = merged(due, sweptSince: start)
        shown = (day, Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))

        let listIDs = Set(tasks.map(\.listID))
        return TodaySnapshot(
            day: day,
            tasks: tasks,
            lists: lists.filter { listIDs.contains($0.id) },
            source: .dueDate,
            fetchedAt: fetchedAt
        )
    }

    /// The open tasks the sweep found, with the app's writes applied over
    /// them, then the tasks completed in the panel today, in order.
    private func merged(_ found: [TodoTask], sweptSince start: Date) -> [TodoTask] {
        var open = found
        // Oldest write first, so that the result never depends on the
        // dictionary's order.
        let byDate = changes.sorted { lhs, rhs in
            lhs.value.at != rhs.value.at ? lhs.value.at < rhs.value.at : lhs.key < rhs.key
        }
        for (id, change) in byDate {
            // A write confirmed after the sweep started: the sweep may have
            // read the task before it. The write wins.
            let isNewer = change.at >= start
            let index = open.firstIndex { $0.id == id }
            switch (change.task, index) {
            case (nil, let index?):
                if isNewer {
                    open.remove(at: index)
                } else {
                    // Found after the deletion: the server has it, and its
                    // word wins.
                    changes[id] = nil
                }
            case (let task?, let index?):
                if isNewer {
                    open[index] = task
                } else {
                    // The server read it open after the write: unticked on
                    // another device. Its state is the server's again.
                    changes[id] = nil
                }
            case (let task?, nil):
                if task.isCompleted {
                    // Ticked in the panel: the sweep asks for open tasks only.
                    // It stays for the day.
                    open.append(task)
                } else if isNewer {
                    // Unticked in the panel after the sweep started.
                    open.append(task)
                } else {
                    // Unticked before the sweep, which did not find it open:
                    // ticked again elsewhere, or no longer due.
                    changes[id] = nil
                }
            case (nil, nil):
                // Deleted: once a sweep that started after the deletion has
                // run, there is nothing left to hide.
                if !isNewer { changes[id] = nil }
            }
        }
        return Self.ordered(open, completedAt: changes.compactMapValues { $0.task?.isCompleted == true ? $0.at : nil })
    }

    // MARK: Order

    /// The open tasks most overdue first: by due day, then oldest first, as
    /// the tasks without an order in My Day (§4.4); a task whose creation
    /// date is unknown comes after the dated ones of its day. Then the
    /// completed tasks, the latest ticked first, as the panel puts a task it
    /// just ticked (`Overlay`). Equal keys keep the order they came in.
    static func ordered(_ tasks: [TodoTask], completedAt: [String: Date]) -> [TodoTask] {
        let placed = tasks.enumerated().map { (position: $0.offset, task: $0.element) }
        let open = placed
            .filter { !$0.task.isCompleted }
            .sorted { lhs, rhs in comesFirst(lhs.task, rhs.task) ?? (lhs.position < rhs.position) }
        let completed = placed
            .filter(\.task.isCompleted)
            .sorted { lhs, rhs in
                let left = completedAt[lhs.task.id] ?? .distantPast
                let right = completedAt[rhs.task.id] ?? .distantPast
                return left != right ? left > right : lhs.position < rhs.position
            }
        return (open + completed).map(\.task)
    }

    /// Whether the open task `lhs` comes before the open task `rhs` in this
    /// order (`ordered(_:completedAt:)`): `nil` when their keys are equal.
    /// Also what `Overlay` puts a task unticked in the panel back in its
    /// place with (step 6.6).
    static func comesFirst(_ lhs: TodoTask, _ rhs: TodoTask) -> Bool? {
        switch (lhs.dueDay, rhs.dueDay) {
        case let (left?, right?) where left != right: return left < right
        // Every open task here has a due day (the filter of `refresh`); one
        // without would come last.
        case (.some, nil): return true
        case (nil, .some): return false
        default: break
        }
        switch (lhs.createdAt, rhs.createdAt) {
        case let (left?, right?): return left != right ? left < right : nil
        case (.some, nil): return true
        case (nil, .some): return false
        case (nil, nil): return nil
        }
    }
}
