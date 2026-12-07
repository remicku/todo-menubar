import Foundation
import Testing
@testable import TodoCore

/// `@MainActor`, like `TodayStore`.
@MainActor
@Suite("Today store")
struct TodayStoreTests {
    @Test("At launch, the saved snapshot is shown at once")
    func launchShowsCache() throws {
        let folder = TemporaryDirectory()
        let snapshot = try fixtureSnapshot()
        try SnapshotStore(directory: folder.url).save(snapshot)

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == snapshot)
        #expect(!store.isStale)
    }

    @Test("Nothing saved: no tasks, nothing stale")
    func launchEmpty() {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.completedTasks.isEmpty)
        #expect(store.remainingCount == 0)
        #expect(!store.isStale)
    }

    @Test("Open and completed tasks keep the snapshot's order; the count is of the open ones")
    func split() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        let snapshot = try fixtureSnapshot()

        store.show(snapshot)

        #expect(store.openTasks == snapshot.tasks.filter { !$0.isCompleted })
        #expect(store.completedTasks == snapshot.tasks.filter { $0.isCompleted })
        // `fixtureSnapshot()`: eight open tasks, one completed.
        #expect(store.openTasks.count == 8)
        #expect(store.completedTasks.count == 1)
        #expect(store.remainingCount == 8)
    }

    @Test("A snapshot from yesterday is stale until today's arrives")
    func yesterdayIsStale() throws {
        let folder = TemporaryDirectory()
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        #expect(store.isStale)
        // Still shown, greyed by the panel.
        #expect(store.remainingCount == 8)

        store.show(try fixtureSnapshot())
        #expect(!store.isStale)
    }

    @Test("A snapshot from another day is stale, whichever way the day differs")
    func otherDayIsStale() throws {
        let folder = TemporaryDirectory()
        // The clock was set back: the snapshot is of tomorrow.
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: 1)))

        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay).isStale)
    }

    @Test("At midnight, the snapshot on screen becomes stale")
    func midnight() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot())
        #expect(!store.isStale)

        store.today = fixtureDay.advanced(by: 1)

        #expect(store.isStale)
    }

    @Test("A new snapshot is shown, and saved for the next launch")
    func showSaves() throws {
        let folder = TemporaryDirectory()
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        let today = try fixtureSnapshot()

        store.show(today)

        #expect(store.snapshot == today)
        #expect(SnapshotStore(directory: folder.url).load() == today)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay).snapshot == today)
    }

    @Test("A snapshot that cannot be saved is shown all the same")
    func showUnsaved() throws {
        let folder = TemporaryDirectory()
        // A file where the cache's folder should be: every save fails.
        try Data().write(to: folder.url)
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        let snapshot = try fixtureSnapshot()

        store.show(snapshot)

        #expect(store.snapshot == snapshot)
        #expect(store.remainingCount == 8)
    }

    @Test("Forgetting clears the screen and the file")
    func forget() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))

        store.forget()

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.remainingCount == 0)
        #expect(!store.isStale)
        #expect(folder.fileNames.isEmpty)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay).snapshot == nil)
    }

    // MARK: Ticks and unticks

    /// A store showing two open tasks, then a completed one.
    private func ticking() -> (store: TodayStore, folder: TemporaryDirectory) {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay, now: { tickDate })
        store.show(sampleSnapshot([sampleTask("open-1"), sampleTask("open-2"), sampleTask("done-1", completed: true)]))
        return (store, folder)
    }

    @Test("A tick shows at once and waits to be sent; the count drops")
    func tick() throws {
        let (store, _) = ticking()

        store.setCompleted(true, for: sampleTask("open-1"))

        #expect(store.openTasks.map(\.id) == ["open-2"])
        #expect(store.completedTasks.map(\.id) == ["open-1", "done-1"])
        #expect(store.remainingCount == 1)
        let queued = try #require(store.queued.first)
        #expect(store.queued.count == 1)
        #expect(queued.change == .complete(taskID: "open-1", listID: "fake-id-0001"))
        #expect(queued.date == tickDate)
    }

    @Test("An untick in Completed brings the task back among the open ones")
    func untick() {
        let (store, _) = ticking()

        store.setCompleted(false, for: sampleTask("done-1", completed: true))

        #expect(store.openTasks.map(\.id) == ["open-1", "open-2", "done-1"])
        #expect(store.completedTasks.isEmpty)
        #expect(store.queued.map(\.change) == [.uncomplete(taskID: "done-1", listID: "fake-id-0001")])
    }

    @Test("A click that changes nothing queues nothing")
    func noChange() {
        let (store, _) = ticking()

        store.setCompleted(false, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("done-1", completed: true))
        store.setCompleted(true, for: sampleTask("not-shown"))

        #expect(store.queued.isEmpty)
    }

    @Test("A tick undone before it is sent leaves nothing to send")
    func tickUndone() {
        let (store, _) = ticking()

        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(false, for: sampleTask("open-1"))

        #expect(store.queued.isEmpty)
        #expect(store.openTasks.map(\.id) == ["open-1", "open-2"])
    }

    @Test("A tick undone once it is out queues the untick")
    func tickUndoneAfterSending() {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        _ = store.nextOperationToSend()

        store.setCompleted(false, for: sampleTask("open-1"))

        #expect(store.sending?.change == .complete(taskID: "open-1", listID: "fake-id-0001"))
        #expect(store.queued.map(\.change) == [.uncomplete(taskID: "open-1", listID: "fake-id-0001")])
        #expect(store.openTasks.map(\.id) == ["open-1", "open-2"])
    }

    @Test("An untick that removing the tick would not show is queued: the phone ticked the task meanwhile")
    func untickAfterPhoneTick() {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        // A refresh: the phone ticked it too.
        store.show(sampleSnapshot([sampleTask("open-2"), sampleTask("open-1", completed: true), sampleTask("done-1", completed: true)]))

        store.setCompleted(false, for: sampleTask("open-1", completed: true))

        #expect(store.queued.map(\.change) == [
            .complete(taskID: "open-1", listID: "fake-id-0001"),
            .uncomplete(taskID: "open-1", listID: "fake-id-0001"),
        ])
        #expect(store.openTasks.map(\.id) == ["open-2", "open-1"])
    }

    @Test("Operations go out oldest first, one at a time; an unsent one is sent again")
    func sendingOrder() {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("open-2"))

        let first = store.nextOperationToSend()
        #expect(first?.taskID == "open-1")
        // Asked again before an answer (the engine stopped and started): the same one.
        #expect(store.nextOperationToSend() == first)
        #expect(store.queued.map(\.taskID) == ["open-2"])
    }

    @Test("A refused tick leaves the queue and the row goes back, saying so; one to retry goes back first in line")
    func dropAndRequeue() throws {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("open-2"))

        let first = try #require(store.nextOperationToSend())
        store.requeueSending(first.id)
        #expect(store.sending == nil)
        #expect(store.queued.map(\.taskID) == ["open-1", "open-2"])
        #expect(store.openTasks.isEmpty)

        let again = try #require(store.nextOperationToSend())
        store.refuseSending(again.id)
        #expect(store.queued.map(\.taskID) == ["open-2"])
        #expect(store.openTasks.map(\.id) == ["open-1"])
        #expect(store.failure(of: sampleTask("open-1")) == .notSaved)
        #expect(store.failure(of: sampleTask("open-2")) == nil)
        #expect(store.canChangeCompletion(of: sampleTask("open-1")))
    }

    @Test("A confirmed tick stays on screen until a refresh started after the answer")
    func settledUntilFreshRefresh() throws {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        let operation = try #require(store.nextOperationToSend())

        // Refreshes 1 to 3 had started when Microsoft answered.
        store.settleSending(operation.id, lastRefresh: 3)
        #expect(store.sending == nil && store.queued.isEmpty)
        #expect(store.settled.count == 1)

        // Refresh 3 read the feed before the write: the task is open there.
        store.show(sampleSnapshot([sampleTask("open-1"), sampleTask("open-2"), sampleTask("done-1", completed: true)]))
        store.clearSettled(before: 3)
        #expect(store.completedTasks.map(\.id) == ["open-1", "done-1"])

        // Refresh 4 started after: whatever it says stands. Here, the phone
        // unticked the task in between.
        store.clearSettled(before: 4)
        #expect(store.settled.isEmpty)
        #expect(store.openTasks.map(\.id) == ["open-1", "open-2"])
    }

    @Test("A ticked task stays in its place among the open ones while the panel keeps it")
    func keepingTicked() {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))

        let open = store.openTasks(keeping: ["open-1"])
        #expect(open.map(\.id) == ["open-1", "open-2"])
        #expect(open.map(\.isCompleted) == [true, false])
        #expect(store.completedTasks(keeping: ["open-1"]).map(\.id) == ["done-1"])
        // The count no longer counts it.
        #expect(store.remainingCount == 1)

        // Let go: it moves to Completed.
        #expect(store.openTasks(keeping: []).map(\.id) == ["open-2"])
        #expect(store.completedTasks(keeping: []).map(\.id) == ["open-1", "done-1"])
        // Unticked meanwhile: open, in its place, whatever the panel keeps.
        store.setCompleted(false, for: sampleTask("open-1", completed: true))
        #expect(store.openTasks(keeping: ["open-1"]).map(\.id) == ["open-1", "open-2"])
        #expect(store.openTasks(keeping: ["open-1"]).map(\.isCompleted) == [false, false])
    }

    @Test("A kept task that leaves the snapshot leaves the list")
    func keepingGone() {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))

        store.show(sampleSnapshot([sampleTask("open-2")]))

        #expect(store.openTasks(keeping: ["open-1"]).map(\.id) == ["open-2"])
        #expect(store.completedTasks(keeping: ["open-1"]).isEmpty)
    }

    // MARK: New tasks

    @Test("A new task shows at the top at once, trimmed, and waits to be sent; the count grows")
    func add() throws {
        let (store, _) = ticking()

        #expect(store.add(title: "  Task 9 \n"))

        let first = try #require(store.openTasks.first)
        #expect(first.title == "Task 9")
        #expect(first.id.hasPrefix("local:"))
        #expect(store.openTasks.map(\.id).dropFirst() == ["open-1", "open-2"])
        #expect(store.remainingCount == 3)
        let queued = try #require(store.queued.first)
        #expect(queued.change == .create(localID: first.id, title: "Task 9"))
        #expect(queued.date == tickDate)
        #expect(store.operationsAdded == 1)
    }

    @Test("A new task goes to the list chosen when it is added; choosing another list afterwards does not move it")
    func addInChosenList() throws {
        let folder = TemporaryDirectory()
        let defaults = TemporaryDefaults()
        let preferences = Preferences(defaults: defaults.defaults)
        let store = TodayStore(
            cache: SnapshotStore(directory: folder.url),
            outbox: Outbox(directory: folder.url),
            today: fixtureDay,
            preferences: preferences,
            now: { tickDate }
        )
        preferences.newTaskList = TaskList(id: "fake-id-0007", name: "List 7", wellKnown: nil)

        store.add(title: "Task 9")
        preferences.newTaskList = nil
        store.add(title: "Task 10")

        let changes = store.queued.map(\.change)
        #expect(changes.count == 2)
        if case .create(_, "Task 9", let listID, nil) = changes.first {
            #expect(listID == "fake-id-0007")
        } else {
            Issue.record("Not the create of Task 9: \(String(describing: changes.first))")
        }
        if case .create(_, "Task 10", let listID, nil) = changes.last {
            #expect(listID == nil)
        } else {
            Issue.record("Not the create of Task 10: \(String(describing: changes.last))")
        }
        // The row of a task added to a list of its own names that list.
        #expect(store.openTasks.map(\.listID).prefix(2) == ["", "fake-id-0007"])
    }

    @Test("Each Refresh asks once")
    func refresh() {
        let (store, _) = ticking()
        #expect(store.refreshesRequested == 0)

        store.refresh()
        store.refresh()

        #expect(store.refreshesRequested == 2)
        // Nothing to send.
        #expect(store.operationsAdded == 0)
    }

    @Test("An empty or blank title adds nothing", arguments: ["", "   ", "\n\t "])
    func addNothing(title: String) {
        let (store, _) = ticking()

        #expect(!store.add(title: title))

        #expect(store.queued.isEmpty)
        #expect(store.operationsAdded == 0)
        #expect(store.openTasks.map(\.id) == ["open-1", "open-2"])
    }

    @Test(
        "Line breaks inside a pasted title become one space each, with the spaces around them",
        arguments: [
            ("Task\n9", "Task 9"),
            ("Task \r\n 9", "Task 9"),
            ("Task\r9", "Task 9"),
            ("Task\n\n\t\n9", "Task 9"),
            ("Task\u{2028}9\u{2029}10", "Task 9 10"),
            ("\n  Task\n9  \n", "Task 9"),
            // Only line breaks change: spaces and tabs inside a line stay.
            ("Task  9\tA", "Task  9\tA"),
        ]
    )
    func addPasted(text: String, title: String) throws {
        let (store, _) = ticking()

        #expect(store.add(title: text))

        let first = try #require(store.openTasks.first)
        #expect(first.title == title)
        #expect(store.queued.first?.change == .create(localID: first.id, title: title))
    }

    @Test("A new task shows before any snapshot")
    func addWithoutSnapshot() {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)

        store.add(title: "Task 9")

        #expect(store.openTasks.map(\.title) == ["Task 9"])
    }

    @Test("While the panel lists tasks by due date, a new task is due today, even over yesterday's tasks after midnight")
    func addByDueDate() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        let yesterday = fixtureDay.advanced(by: -1)
        store.show(sampleSnapshot([sampleTask("open-1")], day: yesterday).labelled(.dueDateFallback))
        #expect(store.isStale)

        store.add(title: "Task 9")

        let first = try #require(store.openTasks.first)
        #expect(first.title == "Task 9")
        #expect(first.dueDay == fixtureDay)
        #expect(!first.isInMyDay)
    }

    @Test("Once Graph has created it, the row shows the server's ID and list, in its place, and the changes queued on it follow")
    func created() throws {
        let (store, _) = ticking()
        store.add(title: "Task 9")
        store.add(title: "Task 10")
        let localID = try #require(store.queued.first?.taskID)
        store.setCompleted(true, for: try #require(store.openTasks.first { $0.id == localID }))
        let create = try #require(store.nextOperationToSend())
        let address = TaskAddress(taskID: "server-1", listID: "fake-id-0001")

        store.recordCreated(create.id, as: address)

        #expect(store.sending?.change == .create(localID: localID, title: "Task 9", created: address))
        #expect(store.sending?.taskID == "server-1")
        // Task 10 stays on top; Task 9 is now ticked, under its new ID.
        #expect(store.openTasks.map(\.title) == ["Task 10", "open-1", "open-2"])
        let task9 = try #require(store.completedTasks.first)
        #expect(task9.id == "server-1" && task9.listID == "fake-id-0001" && task9.title == "Task 9")
        #expect(store.queued.map(\.change).last == .complete(taskID: "server-1", listID: "fake-id-0001"))
        // Another create is not touched.
        #expect(store.queued.first?.taskID.hasPrefix("local:") == true)
    }

    @Test("Only the create being sent can record its task, and only once")
    func createdOnlyOnce() throws {
        let (store, _) = ticking()
        store.add(title: "Task 9")
        let create = try #require(store.nextOperationToSend())
        let address = TaskAddress(taskID: "server-1", listID: "fake-id-0001")

        store.recordCreated(UUID(), as: address)
        #expect(store.sending == create)

        store.recordCreated(create.id, as: address)
        store.recordCreated(create.id, as: TaskAddress(taskID: "server-2", listID: "fake-id-0001"))
        #expect(store.sending?.taskID == "server-1")
    }

    @Test("A new task Graph refuses stays on top, saying so, without the changes made to it, and cannot be ticked")
    func createDropped() throws {
        let (store, folder) = ticking()
        store.add(title: "Task 9")
        let localID = try #require(store.queued.first?.taskID)
        store.setCompleted(true, for: try #require(store.openTasks.first))
        store.setCompleted(true, for: sampleTask("open-1"))

        let create = try #require(store.nextOperationToSend())
        store.refuseSending(create.id)

        #expect(store.queued.map(\.taskID) == ["open-1"])
        let row = try #require(store.openTasks.first)
        #expect(row.id == localID && row.title == "Task 9" && !row.isCompleted)
        #expect(store.failure(of: row) == .notSaved)
        #expect(!store.canChangeCompletion(of: row))
        store.setCompleted(true, for: row)
        #expect(store.queued.map(\.taskID) == ["open-1"])
        // Refused: not in the outbox, which holds only what waits.
        #expect(Outbox(directory: folder.url).load().map(\.taskID) == ["open-1"])
    }

    @Test("A new task My Day refuses stays, as not in My Day, and the tick made on it still goes to Graph's task")
    func createNotInMyDay() throws {
        let (store, _) = ticking()
        store.add(title: "Task 10")
        store.setCompleted(true, for: try #require(store.openTasks.first))
        let create = try #require(store.nextOperationToSend())
        store.recordCreated(create.id, as: TaskAddress(taskID: "server-1", listID: "fake-id-0001"))

        store.refuseSending(create.id)

        #expect(store.queued.map(\.change) == [.complete(taskID: "server-1", listID: "fake-id-0001")])
        let row = try #require(store.completedTasks.first)
        #expect(row.id == "server-1" && row.title == "Task 10")
        #expect(store.failure(of: row) == .notInMyDay)
        #expect(store.canChangeCompletion(of: row))
    }

    @Test("Retry sends a refused change again, as a change made now, and the row no longer says it failed")
    func retry() throws {
        let clock = ManualClock(startDate: tickDate)
        let folder = TemporaryDirectory()
        let store = TodayStore(
            cache: SnapshotStore(directory: folder.url),
            outbox: Outbox(directory: folder.url),
            today: fixtureDay,
            now: { clock.date }
        )
        store.show(sampleSnapshot([sampleTask("open-1"), sampleTask("open-2")]))
        store.setCompleted(true, for: sampleTask("open-1"))
        store.add(title: "Task 9")
        let localID = try #require(store.queued.last?.taskID)
        let tick = try #require(store.nextOperationToSend())
        store.refuseSending(tick.id)
        let create = try #require(store.nextOperationToSend())
        store.recordCreated(create.id, as: TaskAddress(taskID: "server-1", listID: "fake-id-0001"))
        store.refuseSending(create.id)
        let added = store.operationsAdded
        clock.advance(by: .seconds(60))

        store.retry(sampleTask("open-1"))
        store.retry(try #require(store.openTasks.first { $0.id == "server-1" }))

        #expect(store.queued.map(\.change) == [
            .complete(taskID: "open-1", listID: "fake-id-0001"),
            .create(localID: localID, title: "Task 9", created: TaskAddress(taskID: "server-1", listID: "fake-id-0001")),
        ])
        #expect(store.queued.allSatisfy { $0.id != tick.id && $0.id != create.id })
        // 24 hours from the retry, not from the first try.
        #expect(store.queued.map(\.date) == [tickDate.addingTimeInterval(60), tickDate.addingTimeInterval(60)])
        #expect(store.operationsAdded == added + 2)
        #expect(store.failure(of: sampleTask("open-1")) == nil)
        #expect(store.completedTasks.first?.id == "open-1")
        #expect(Outbox(directory: folder.url).load().count == 2)
        // Nothing refused is left to retry.
        store.retry(sampleTask("open-2"))
        #expect(store.queued.count == 2)
    }

    @Test("A new tick or untick replaces a refused one")
    func newChangeReplacesRefusal() throws {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.refuseSending(try #require(store.nextOperationToSend()).id)
        #expect(store.failure(of: sampleTask("open-1")) == .notSaved)

        store.setCompleted(true, for: sampleTask("open-1"))

        #expect(store.failure(of: sampleTask("open-1")) == nil)
        #expect(store.queued.map(\.taskID) == ["open-1"])
    }

    @Test("Refusals are forgotten the next day, and at sign-out; a change given up after 24 hours shows none")
    func refusalsForgotten() throws {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.add(title: "Task 9")
        store.refuseSending(try #require(store.nextOperationToSend()).id)
        store.refuseSending(try #require(store.nextOperationToSend()).id)
        #expect(store.openTasks.map(\.title) == ["Task 9", "open-1", "open-2"])

        store.today = fixtureDay.advanced(by: 1)

        #expect(store.failure(of: sampleTask("open-1")) == nil)
        #expect(store.openTasks.map(\.title) == ["open-1", "open-2"])

        store.setCompleted(true, for: sampleTask("open-2"))
        store.refuseSending(try #require(store.nextOperationToSend()).id)
        store.forget()
        store.show(sampleSnapshot([sampleTask("open-2")]))
        #expect(store.failure(of: sampleTask("open-2")) == nil)

        store.setCompleted(true, for: sampleTask("open-2"))
        store.expireSending(try #require(store.nextOperationToSend()).id)
        #expect(store.failure(of: sampleTask("open-2")) == nil)
    }

    @Test("The top of My Day: the largest order of the snapshot of that day, completed tasks included")
    func topMyDayOrder() {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), outbox: Outbox(directory: folder.url), today: fixtureDay)
        #expect(store.topMyDayOrder(on: fixtureDay) == nil)

        let early = Date(timeIntervalSinceReferenceDate: 816_000_000)
        let late = early.addingTimeInterval(3600)
        store.show(sampleSnapshot([
            orderedTask("open-1", order: early),
            sampleTask("due-1"),
            orderedTask("done-1", order: late, completed: true),
        ]))
        #expect(store.topMyDayOrder(on: fixtureDay) == late)
        // Another day's My Day is not this one's.
        #expect(store.topMyDayOrder(on: fixtureDay.advanced(by: 1)) == nil)

        store.show(sampleSnapshot([sampleTask("due-1")]))
        #expect(store.topMyDayOrder(on: fixtureDay) == nil)
    }

    @Test("Forgetting drops the changes not sent too, and deletes the outbox")
    func forgetDropsOperations() throws {
        let (store, folder) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("open-2"))
        let sent = try #require(store.nextOperationToSend())
        store.settleSending(sent.id, lastRefresh: 1)
        _ = store.nextOperationToSend()
        store.setCompleted(false, for: sampleTask("done-1", completed: true))

        #expect(folder.fileNames.contains("outbox.json"))

        store.forget()

        #expect(store.queued.isEmpty && store.sending == nil && store.settled.isEmpty)
        #expect(store.openTasks.isEmpty && store.completedTasks.isEmpty)
        #expect(folder.fileNames.isEmpty)
    }

    // MARK: Outbox (step 4.4)

    @Test("The changes not answered are saved as they come, and a new store shows them at launch, in order")
    func outboxAtLaunch() throws {
        let (store, folder) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.add(title: "Task 9")

        let again = TodayStore(
            cache: SnapshotStore(directory: folder.url),
            outbox: Outbox(directory: folder.url),
            today: fixtureDay
        )

        #expect(again.queued == store.queued)
        #expect(again.completedTasks.map(\.id) == ["open-1", "done-1"])
        #expect(again.openTasks.map(\.title) == ["Task 9", "open-2"])
    }

    @Test("The outbox keeps the one being sent first, loses the answered ones, and is no file once empty")
    func outboxFollowsQueue() throws {
        let (store, folder) = ticking()
        let outbox = Outbox(directory: folder.url)
        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("open-2"))
        let ids = store.queued.map(\.id)

        let first = try #require(store.nextOperationToSend())
        #expect(outbox.load().map(\.id) == ids)
        store.requeueSending(first.id)
        #expect(outbox.load().map(\.id) == ids)

        _ = store.nextOperationToSend()
        store.settleSending(first.id, lastRefresh: 1)
        #expect(outbox.load().map(\.id) == [ids[1]])

        // An untick that undoes a tick still queued: nothing left to send.
        store.setCompleted(false, for: sampleTask("open-2"))
        #expect(store.queued.isEmpty && store.sending == nil)
        #expect(!folder.fileNames.contains("outbox.json"))
    }

    @Test("A create's request is written down before it goes, cleared when it made nothing, and replaced by the task Graph made")
    func createAttempt() throws {
        let (store, folder) = ticking()
        let outbox = Outbox(directory: folder.url)
        store.setCompleted(true, for: sampleTask("open-1"))
        store.add(title: "Task 9")
        let tick = try #require(store.nextOperationToSend())

        // Only a create is marked.
        store.recordCreateAttempt(tick.id, at: tickDate)
        #expect(outbox.load().map(\.maybeCreatedSince) == [nil, nil])
        store.settleSending(tick.id, lastRefresh: 1)

        let create = try #require(store.nextOperationToSend())
        store.recordCreateAttempt(create.id, at: tickDate)
        #expect(outbox.load().map(\.maybeCreatedSince) == [tickDate])
        store.recordCreateAttempt(create.id, at: nil)
        #expect(outbox.load().map(\.maybeCreatedSince) == [nil])

        store.recordCreateAttempt(create.id, at: tickDate)
        let address = TaskAddress(taskID: "server-1", listID: "fake-id-0001")
        store.recordCreated(create.id, as: address)
        let saved = try #require(outbox.load().first)
        #expect(saved.maybeCreatedSince == nil)
        #expect(saved.change == .create(localID: create.taskID, title: "Task 9", created: address))
        // Graph made it: no later request can make another.
        store.recordCreateAttempt(create.id, at: tickDate)
        #expect(outbox.load().first?.maybeCreatedSince == nil)
    }

    @Test("A change given up after 24 hours goes with the changes made to its task, and the panel is told until it closes")
    func expired() throws {
        let (store, folder) = ticking()
        store.add(title: "Task 9")
        let localID = try #require(store.queued.first?.taskID)
        store.setCompleted(true, for: try #require(store.openTasks.first))
        store.setCompleted(true, for: sampleTask("open-1"))
        let create = try #require(store.nextOperationToSend())

        store.expireSending(UUID())
        #expect(!store.hasExpiredChanges)
        store.expireSending(create.id)

        #expect(store.hasExpiredChanges)
        #expect(store.queued.map(\.taskID) == ["open-1"])
        #expect(!store.openTasks.contains { $0.id == localID } && !store.completedTasks.contains { $0.id == localID })
        #expect(Outbox(directory: folder.url).load().map(\.taskID) == ["open-1"])

        store.acknowledgeExpiredChanges()
        #expect(!store.hasExpiredChanges)

        let next = try #require(store.nextOperationToSend())
        store.expireSending(next.id)
        #expect(store.hasExpiredChanges)
        store.forget()
        #expect(!store.hasExpiredChanges)
    }
}

/// When the tests' ticks happen.
let tickDate = Date(timeIntervalSinceReferenceDate: 816_000_200)

/// A task of the default list with only what the store and the overlay read.
func sampleTask(_ id: String, completed: Bool = false) -> TodoTask {
    TodoTask(
        id: id, listID: "fake-id-0001", title: id, isCompleted: completed, importance: .normal,
        dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: nil,
        myDayOrder: nil, isRecurring: false, isInMyDay: true
    )
}

/// A task of My Day with an order (`CommittedOrder`).
func orderedTask(_ id: String, order: Date, completed: Bool = false) -> TodoTask {
    TodoTask(
        id: id, listID: "fake-id-0001", title: id, isCompleted: completed, importance: .normal,
        dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: nil,
        myDayOrder: order, isRecurring: false, isInMyDay: true
    )
}

/// A snapshot of `fixtureDay` holding `tasks`.
func sampleSnapshot(_ tasks: [TodoTask], day: LocalDay = fixtureDay) -> TodaySnapshot {
    TodaySnapshot(day: day, tasks: tasks, lists: [], source: .myDay, fetchedAt: tickDate)
}
