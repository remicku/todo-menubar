import Foundation
import Testing
@testable import TodoCore

@Suite("Overlay of pending operations")
struct OverlayTests {
    /// Two open tasks, in My Day's order, then a completed one: the shape of
    /// a snapshot from the provider (§4.4).
    private let snapshot = TodaySnapshot(
        day: fixtureDay,
        tasks: [task("open-1"), task("open-2"), task("done-1", completed: true)],
        lists: [],
        source: .myDay,
        fetchedAt: Date(timeIntervalSinceReferenceDate: 816_000_000)
    )

    @Test("Without operations, the snapshot's tasks, none pending")
    func noOperation() throws {
        let overlay = Overlay([], on: snapshot)
        #expect(overlay.tasks == snapshot.tasks)
        #expect(overlay.pendingIDs.isEmpty)

        // The same with every shape of task the M0 fixtures hold.
        let real = try fixtureSnapshot()
        #expect(Overlay([], on: real).tasks == real.tasks)
    }

    @Test("A ticked task stays ticked when a refresh brings the old server state")
    func tickSurvivesRefresh() {
        let operations = [operation(.complete(taskID: "open-1", listID: "fake-id-0001"))]
        #expect(Overlay(operations, on: snapshot).tasks.first { $0.id == "open-1" }?.isCompleted == true)

        // A refresh that read the feed before the server acted: the task is
        // still open there, and a little later.
        let refreshed = TodaySnapshot(
            day: snapshot.day, tasks: snapshot.tasks, lists: [], source: .myDay,
            fetchedAt: snapshot.fetchedAt.addingTimeInterval(15)
        )
        let overlay = Overlay(operations, on: refreshed)

        #expect(overlay.tasks.first { $0.id == "open-1" }?.isCompleted == true)
        #expect(overlay.pendingIDs == ["open-1"])
    }

    @Test("Once the server has the change, the operation changes nothing more")
    func changeAlreadyOnServer() {
        let tick = [operation(.complete(taskID: "done-1", listID: "fake-id-0001"))]
        #expect(Overlay(tick, on: snapshot).tasks == snapshot.tasks)

        let untick = [operation(.uncomplete(taskID: "open-1", listID: "fake-id-0001"))]
        #expect(Overlay(untick, on: snapshot).tasks == snapshot.tasks)
    }

    @Test("Ticking then unticking cancels out")
    func tickThenUntick() {
        let operations = [
            operation(.complete(taskID: "open-2", listID: "fake-id-0001")),
            operation(.uncomplete(taskID: "open-2", listID: "fake-id-0001")),
        ]
        #expect(Overlay(operations, on: snapshot).tasks == snapshot.tasks)

        // And the other way round, on a completed task.
        let reversed = [
            operation(.uncomplete(taskID: "done-1", listID: "fake-id-0001")),
            operation(.complete(taskID: "done-1", listID: "fake-id-0001")),
        ]
        #expect(Overlay(reversed, on: snapshot).tasks == snapshot.tasks)
    }

    @Test("A ticked task becomes the first completed one; unticked, one with no key to sort on is the last open one")
    func tickKeepsPlace() {
        let ticked = Overlay([operation(.complete(taskID: "open-1", listID: "fake-id-0001"))], on: snapshot)
        #expect(ticked.tasks.map(\.id) == ["open-2", "open-1", "done-1"])
        #expect(ticked.tasks.map(\.isCompleted) == [false, true, true])

        let unticked = Overlay([operation(.uncomplete(taskID: "done-1", listID: "fake-id-0001"))], on: snapshot)
        #expect(unticked.tasks.map(\.id) == ["open-1", "open-2", "done-1"])
        #expect(unticked.tasks.map(\.isCompleted) == [false, false, false])
    }

    @Test("An unticked task goes back to its place in My Day's order, not to the bottom, and stays there when the refresh comes")
    func untickInMyDayOrder() {
        let hour: TimeInterval = 60 * 60
        let base = Date(timeIntervalSinceReferenceDate: 816_000_000)
        // A completed task keeps its `CommittedOrder` (step 6.6: unticked
        // on the phone, the owner's test tasks went back to the top).
        let snapshot = TodaySnapshot(
            day: fixtureDay,
            tasks: [
                orderedTask("open-a", order: base + 3 * hour),
                orderedTask("open-b", order: base + hour),
                task("due-today", inMyDay: false),
                orderedTask("done-c", order: base + 2 * hour, completed: true),
                orderedTask("done-d", order: base + 4 * hour, completed: true),
            ],
            lists: [], source: .myDay, fetchedAt: base
        )

        let unticked = Overlay([
            operation(.uncomplete(taskID: "done-c", listID: "fake-id-0001")),
            operation(.uncomplete(taskID: "done-d", listID: "fake-id-0001")),
        ], on: snapshot)

        #expect(unticked.tasks.map(\.id) == ["done-d", "open-a", "done-c", "open-b", "due-today"])
        // The refresh after the write sorts them the same way: no jump.
        var refreshed = snapshot.tasks
        for index in refreshed.indices { refreshed[index].isCompleted = false }
        #expect(MyDayFeedProvider.ordered(refreshed).map(\.id) == unticked.tasks.map(\.id))
    }

    @Test("An unticked task goes below the tasks created or added to My Day in the panel; one of those stays on top")
    func untickBelowCreated() {
        let base = Date(timeIntervalSinceReferenceDate: 816_000_000)
        let snapshot = TodaySnapshot(
            day: fixtureDay,
            tasks: [
                orderedTask("open-a", order: base),
                task("due-today", inMyDay: false),
                orderedTask("done-b", order: base + 3600, completed: true),
            ],
            lists: [], source: .myDay, fetchedAt: base
        )
        let create = PendingOperation.create(title: "New", at: base)

        let overlay = Overlay([
            create,
            operation(.addToMyDay(taskID: "due-today", listID: "fake-id-0001")),
            operation(.uncomplete(taskID: "done-b", listID: "fake-id-0001")),
            operation(.complete(taskID: create.taskID, listID: "")),
            operation(.uncomplete(taskID: create.taskID, listID: "")),
        ], on: snapshot)

        #expect(overlay.tasks.map(\.id) == ["due-today", create.taskID, "done-b", "open-a"])
        #expect(overlay.tasks.allSatisfy { !$0.isCompleted })
    }

    @Test("In a snapshot of tasks by due date, an unticked task goes back by its due day", arguments: [
        TodaySnapshot.Source.dueDate, .dueDateFallback,
    ])
    func untickByDueDate(source: TodaySnapshot.Source) {
        func due(_ id: String, daysAgo: Int, completed: Bool = false) -> TodoTask {
            TodoTask(
                id: id, listID: "fake-id-0001", title: id, isCompleted: completed, importance: .normal,
                dueDay: fixtureDay.advanced(by: -daysAgo), reminderDate: nil, isReminderOn: false, createdAt: nil,
                myDayOrder: nil, isRecurring: false, isInMyDay: false
            )
        }
        let snapshot = TodaySnapshot(
            day: fixtureDay,
            tasks: [due("yesterday", daysAgo: 1), due("today", daysAgo: 0), due("two-days-ago", daysAgo: 2, completed: true)],
            lists: [], source: source, fetchedAt: Date(timeIntervalSinceReferenceDate: 816_000_000)
        )

        let overlay = Overlay([operation(.uncomplete(taskID: "two-days-ago", listID: "fake-id-0001"))], on: snapshot)

        #expect(overlay.tasks.map(\.id) == ["two-days-ago", "yesterday", "today"])
    }

    @Test("A created task appears at the top, pending")
    func create() throws {
        let created = operation(.create(localID: "local:1", title: "Task 9"))
        let overlay = Overlay([created], on: snapshot)

        let first = try #require(overlay.tasks.first)
        #expect(first.id == "local:1")
        #expect(first.title == "Task 9")
        #expect(!first.isCompleted)
        #expect(first.isInMyDay)
        #expect(first.createdAt == created.date)
        #expect(overlay.isPending(first))
        // The snapshot's tasks follow, as they were, and are not pending.
        #expect(Array(overlay.tasks.dropFirst()) == snapshot.tasks)
        #expect(!snapshot.tasks.contains { overlay.isPending($0) })
    }

    @Test("A created task shows the list chosen for it, then the one Graph created it in; none for the default list")
    func createInList() throws {
        let chosen = Overlay([operation(.create(localID: "local:1", title: "Task 9", listID: "fake-id-0007"))], on: snapshot)
        #expect(chosen.tasks.first?.listID == "fake-id-0007")

        let created = Overlay([operation(.create(
            localID: "local:1",
            title: "Task 9",
            listID: "fake-id-0007",
            created: TaskAddress(taskID: "fake-id-0045", listID: "fake-id-0001")
        ))], on: snapshot)
        #expect(created.tasks.first?.listID == "fake-id-0001")

        let inDefault = Overlay([operation(.create(localID: "local:1", title: "Task 9"))], on: snapshot)
        #expect(inDefault.tasks.first?.listID == "")
    }

    @Test("Two quick adds: the newer is on top, as on the phone")
    func twoCreates() {
        let overlay = Overlay([
            operation(.create(localID: "local:1", title: "Task 9")),
            operation(.create(localID: "local:2", title: "Task 10")),
        ], on: snapshot)

        #expect(overlay.tasks.map(\.id) == ["local:2", "local:1", "open-1", "open-2", "done-1"])
        #expect(overlay.pendingIDs == ["local:1", "local:2"])
    }

    @Test("The same create twice shows one task")
    func createTwice() {
        let created = operation(.create(localID: "local:1", title: "Task 9"))
        #expect(Overlay([created, created], on: snapshot).tasks.map(\.id) == ["local:1", "open-1", "open-2", "done-1"])
    }

    @Test("Created tasks show before any snapshot")
    func createWithoutSnapshot() {
        let overlay = Overlay([operation(.create(localID: "local:1", title: "Task 9"))], on: nil)
        #expect(overlay.tasks.map(\.id) == ["local:1"])
        #expect(Overlay([], on: nil).tasks.isEmpty)
    }

    @Test("In a snapshot of tasks by due date, a created task is due today, not in My Day", arguments: [
        TodaySnapshot.Source.dueDate,
        .dueDateFallback,
    ])
    func createByDueDate(source: TodaySnapshot.Source) throws {
        let byDueDate = snapshot.labelled(source)
        let created = operation(.create(localID: "local:1", title: "Task 9"))
        let today = fixtureDay.advanced(by: 1)

        let first = try #require(Overlay([created], on: byDueDate, today: today).tasks.first)

        #expect(first.id == "local:1")
        #expect(first.dueDay == today)
        #expect(!first.isInMyDay)
        // Without a day given, the snapshot's own.
        #expect(Overlay([created], on: byDueDate).tasks.first?.dueDay == fixtureDay)
        // In My Day, none.
        #expect(Overlay([created], on: snapshot, today: today).tasks.first?.dueDay == nil)
    }

    @Test("A created task can be ticked before the server has it")
    func tickCreated() {
        let overlay = Overlay([
            operation(.create(localID: "local:1", title: "Task 9")),
            operation(.complete(taskID: "local:1", listID: "")),
        ], on: snapshot)

        #expect(overlay.tasks.map(\.id) == ["open-1", "open-2", "local:1", "done-1"])
        #expect(overlay.tasks.first { $0.id == "local:1" }?.isCompleted == true)
    }

    @Test("Once Graph has made it, a created task shows under the server's ID and list, then as the snapshot has it")
    func createdOnServer() throws {
        let created = operation(.create(
            localID: "local:1",
            title: "Task 9",
            created: TaskAddress(taskID: "server-1", listID: "fake-id-0002")
        ))

        // My Day does not have it yet: shown at the top, from the operation.
        let before = Overlay([created], on: snapshot)
        let first = try #require(before.tasks.first)
        #expect(first.id == "server-1" && first.listID == "fake-id-0002" && first.title == "Task 9")
        #expect(before.pendingIDs == ["server-1"])

        // The refresh brought it: shown once, as the server has it, where the
        // provider put it.
        let fromServer = TodoTask(
            id: "server-1", listID: "fake-id-0002", title: "Task 9 (server)", isCompleted: false, importance: .normal,
            dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: nil,
            myDayOrder: nil, isRecurring: false, isInMyDay: true
        )
        let withIt = TodaySnapshot(
            day: snapshot.day, tasks: [task("open-1"), fromServer, task("done-1", completed: true)],
            lists: [], source: .myDay, fetchedAt: snapshot.fetchedAt
        )
        let after = Overlay([created], on: withIt)
        #expect(after.tasks == withIt.tasks)
    }

    @Test("A task due today, added to My Day, goes to the top")
    func addToMyDay() throws {
        // A task the sweep added: due today, not in My Day, last of the open ones.
        let withDue = TodaySnapshot(
            day: snapshot.day,
            tasks: [task("open-1"), task("due-1", inMyDay: false), task("done-1", completed: true)],
            lists: [], source: .myDay, fetchedAt: snapshot.fetchedAt
        )
        let overlay = Overlay([operation(.addToMyDay(taskID: "due-1", listID: "fake-id-0001"))], on: withDue)

        #expect(overlay.tasks.map(\.id) == ["due-1", "open-1", "done-1"])
        #expect(try #require(overlay.tasks.first).isInMyDay)
        #expect(overlay.pendingIDs == ["due-1"])

        // A task in My Day already keeps its place.
        let inMyDay = Overlay([operation(.addToMyDay(taskID: "open-2", listID: "fake-id-0001"))], on: snapshot)
        #expect(inMyDay.tasks == snapshot.tasks)
    }

    @Test("An operation on a task missing from the snapshot is ignored")
    func missingTask() {
        let overlay = Overlay([
            operation(.complete(taskID: "deleted", listID: "fake-id-0001")),
            operation(.uncomplete(taskID: "deleted", listID: "fake-id-0001")),
            operation(.addToMyDay(taskID: "deleted", listID: "fake-id-0001")),
        ], on: snapshot)

        #expect(overlay.tasks == snapshot.tasks)
        #expect(overlay.pendingIDs.isEmpty)
    }

    @Test("Temporary IDs differ, and none can be one of Microsoft's")
    func temporaryIDs() {
        let date = Date(timeIntervalSinceReferenceDate: 816_000_100)
        let first = PendingOperation.create(title: "Task 9", at: date)
        let second = PendingOperation.create(title: "Task 9", at: date)
        #expect(first.taskID != second.taskID)
        #expect(first.id != second.id)

        // Microsoft's IDs: letters, digits, `-`, `_` and `=` (PLAN.md G17).
        let microsoftAlphabet = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_="))
        #expect(!first.taskID.unicodeScalars.allSatisfy { microsoftAlphabet.contains($0) })
    }

    // MARK: Helpers

    /// An operation made at a fixed time.
    private func operation(_ change: PendingOperation.Change) -> PendingOperation {
        PendingOperation(change, at: Date(timeIntervalSinceReferenceDate: 816_000_100))
    }
}

/// A task with only what the overlay reads.
private func task(_ id: String, completed: Bool = false, inMyDay: Bool = true) -> TodoTask {
    TodoTask(
        id: id, listID: "fake-id-0001", title: id, isCompleted: completed, importance: .normal,
        dueDay: inMyDay ? nil : fixtureDay, reminderDate: nil, isReminderOn: false, createdAt: nil,
        myDayOrder: nil, isRecurring: false, isInMyDay: inMyDay
    )
}
