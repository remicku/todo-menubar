import Foundation

/// The tasks the panel shows: the last snapshot with the pending operations
/// applied (PLAN.md §4.2, §4.6).
///
/// A pure function of its two inputs, computed again whenever either one
/// changes. A refresh that lands while an operation waits cannot make its
/// row flicker: the operation is applied to the new snapshot as it was to
/// the old one, until the server has confirmed it and it leaves the queue.
public struct Overlay: Equatable, Sendable {
    /// The snapshot's tasks with the operations applied: the open tasks,
    /// then the completed ones, as in `TodaySnapshot.tasks`.
    public let tasks: [TodoTask]
    /// The IDs of the tasks in `tasks` that an operation changed or added,
    /// and that the server has not confirmed yet.
    public let pendingIDs: Set<String>

    /// Applies `operations` to the tasks of `snapshot`, oldest first.
    ///
    /// - A ticked task keeps its place: it becomes the first completed
    ///   task, and the refresh after the write puts it where Microsoft
    ///   does. An unticked task goes back to its place among the open ones,
    ///   by the order of the snapshot's source (`MyDayFeedProvider` or
    ///   `DueDateProvider`), where the refresh will show it too; it used to
    ///   go last, and jumped up a second or two later (step 6.6). It never
    ///   goes above a task created or added to My Day in the panel, which
    ///   is on top until the snapshot has it.
    /// - A created task goes to the top, as the app asks the server to put
    ///   it (decision 27): of two, the newer is above. It shows under its
    ///   temporary ID, then under the server's once Graph has created it,
    ///   with its list (before, the list chosen for it, if any); once the
    ///   snapshot has that ID, the snapshot's task
    ///   shows instead, where the provider put it. In a snapshot of tasks
    ///   listed by due date, it is due `today`, as the engine makes it
    ///   (step 6.2), rather than in My Day.
    /// - A task added to My Day goes to the top too, unless it is in My Day
    ///   already.
    /// - An operation on a task that is not shown changes nothing. The task
    ///   was deleted, moved to another list (its ID changed, G6), or no
    ///   longer belongs to today.
    ///
    /// - Parameters:
    ///   - snapshot: `nil` before the first one; created tasks show all the
    ///     same.
    ///   - today: the day of the person at the Mac, the due day of a task
    ///     created while the snapshot lists tasks by due date; the
    ///     snapshot's own day when `nil`.
    public init(_ operations: [PendingOperation], on snapshot: TodaySnapshot?, today: LocalDay? = nil) {
        var tasks = snapshot?.tasks ?? []
        var pendingIDs: Set<String> = []
        // Where a created task goes, as the engine sends it (`makeTodays`).
        let createdDueDay = snapshot.flatMap { $0.source.isMyDay ? nil : (today ?? $0.day) }
        // The order of the open tasks, as the source sorts them (§4.4).
        let comesFirst = snapshot?.source.isMyDay == false ? DueDateProvider.comesFirst : MyDayFeedProvider.comesFirst
        // The tasks put on top by an operation: created, or added to My Day.
        var onTop: Set<String> = []
        // Where the snapshot has them among the completed tasks, at the end.
        // A task ticked by an operation here is still where it was open.
        let completedInSnapshot = Set(snapshot?.tasks.filter(\.isCompleted).map(\.id) ?? [])

        for operation in operations {
            let index = tasks.firstIndex { $0.id == operation.taskID }
            switch (operation.change, index) {
            case (.complete, let index?):
                tasks[index].isCompleted = true
            case (.uncomplete, let index?):
                // Still in its open place (open in the snapshot, ticked by
                // an operation here, or on top): it only changes state.
                guard completedInSnapshot.contains(operation.taskID), !onTop.contains(operation.taskID) else {
                    tasks[index].isCompleted = false
                    break
                }
                var task = tasks.remove(at: index)
                task.isCompleted = false
                // Before the first open task it comes before, below the
                // tasks on top; after every open task if none. The open
                // tasks come first at the end whatever the position among
                // the completed ones.
                let place = tasks.firstIndex { other in
                    !other.isCompleted && !onTop.contains(other.id) && comesFirst(task, other) == true
                }
                tasks.insert(task, at: place ?? tasks.endIndex)
            case (.create(_, let title, let listID, let created), nil):
                tasks.insert(
                    Self.createdTask(
                        id: operation.taskID,
                        listID: created?.listID ?? listID ?? "",
                        title: title,
                        dueDay: createdDueDay,
                        at: operation.date
                    ),
                    at: 0
                )
                onTop.insert(operation.taskID)
            case (.addToMyDay, let index?):
                if !tasks[index].isInMyDay {
                    var task = tasks.remove(at: index)
                    task.isInMyDay = true
                    tasks.insert(task, at: 0)
                    onTop.insert(operation.taskID)
                }
            case (.create, .some):
                // The snapshot has the task the server created, as My Day has
                // it; or the same create came twice. SwiftUI needs each ID
                // only once.
                break
            case (.complete, nil), (.uncomplete, nil), (.addToMyDay, nil):
                // The task is not shown: nothing to change, nothing pending.
                continue
            }
            pendingIDs.insert(operation.taskID)
        }

        // A tick changes a task's part without moving it: open tasks first,
        // then completed ones, each part in the order reached above.
        self.tasks = tasks.filter { !$0.isCompleted } + tasks.filter(\.isCompleted)
        self.pendingIDs = pendingIDs
    }

    /// Whether `task` shows a change the server has not confirmed yet.
    public func isPending(_ task: TodoTask) -> Bool {
        pendingIDs.contains(task.id)
    }

    /// A task as the panel shows it before the snapshot has it: the title,
    /// and its list: the one Graph created it in, or before that the one
    /// the person chose for it (step 6.3). For the default list, until Graph
    /// has created it, `listID` is empty, which names no list and shows
    /// none, as the default list shows none. In My Day, unless it is given
    /// a due day instead.
    private static func createdTask(id: String, listID: String, title: String, dueDay: LocalDay?, at date: Date) -> TodoTask {
        TodoTask(
            id: id,
            listID: listID,
            title: title,
            isCompleted: false,
            importance: .normal,
            dueDay: dueDay,
            reminderDate: nil,
            isReminderOn: false,
            createdAt: date,
            myDayOrder: nil,
            isRecurring: false,
            isInMyDay: dueDay == nil
        )
    }
}
