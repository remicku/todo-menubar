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

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == snapshot)
        #expect(!store.isStale)
    }

    @Test("Nothing saved: no tasks, nothing stale")
    func launchEmpty() {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.completedTasks.isEmpty)
        #expect(store.remainingCount == 0)
        #expect(!store.isStale)
    }

    @Test("Open and completed tasks keep the snapshot's order; the count is of the open ones")
    func split() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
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

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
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

        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).isStale)
    }

    @Test("At midnight, the snapshot on screen becomes stale")
    func midnight() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot())
        #expect(!store.isStale)

        store.today = fixtureDay.advanced(by: 1)

        #expect(store.isStale)
    }

    @Test("A new snapshot is shown, and saved for the next launch")
    func showSaves() throws {
        let folder = TemporaryDirectory()
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        let today = try fixtureSnapshot()

        store.show(today)

        #expect(store.snapshot == today)
        #expect(SnapshotStore(directory: folder.url).load() == today)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).snapshot == today)
    }

    @Test("A snapshot that cannot be saved is shown all the same")
    func showUnsaved() throws {
        let folder = TemporaryDirectory()
        // A file where the cache's folder should be: every save fails.
        try Data().write(to: folder.url)
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        let snapshot = try fixtureSnapshot()

        store.show(snapshot)

        #expect(store.snapshot == snapshot)
        #expect(store.remainingCount == 8)
    }

    @Test("Forgetting clears the screen and the file")
    func forget() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))

        store.forget()

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.remainingCount == 0)
        #expect(!store.isStale)
        #expect(folder.fileNames.isEmpty)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).snapshot == nil)
    }

    // MARK: Ticks and unticks

    /// A store showing two open tasks, then a completed one.
    private func ticking() -> (store: TodayStore, folder: TemporaryDirectory) {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay, now: { tickDate })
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

    @Test("A refused operation is dropped and the row goes back; one to retry goes back first in line")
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
        store.dropSending(again.id)
        #expect(store.queued.map(\.taskID) == ["open-2"])
        #expect(store.openTasks.map(\.id) == ["open-1"])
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

    @Test("Forgetting drops the changes not sent too")
    func forgetDropsOperations() throws {
        let (store, _) = ticking()
        store.setCompleted(true, for: sampleTask("open-1"))
        store.setCompleted(true, for: sampleTask("open-2"))
        let sent = try #require(store.nextOperationToSend())
        store.settleSending(sent.id, lastRefresh: 1)
        _ = store.nextOperationToSend()
        store.setCompleted(false, for: sampleTask("done-1", completed: true))

        store.forget()

        #expect(store.queued.isEmpty && store.sending == nil && store.settled.isEmpty)
        #expect(store.openTasks.isEmpty && store.completedTasks.isEmpty)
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

/// A snapshot of `fixtureDay` holding `tasks`.
func sampleSnapshot(_ tasks: [TodoTask], day: LocalDay = fixtureDay) -> TodaySnapshot {
    TodaySnapshot(day: day, tasks: tasks, lists: [], source: .myDay, fetchedAt: tickDate)
}
