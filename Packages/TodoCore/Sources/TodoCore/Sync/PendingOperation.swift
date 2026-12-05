import Foundation

/// A change the person made in the panel that Microsoft has not confirmed
/// yet (PLAN.md §4.6).
///
/// Every action becomes one: the panel shows it at once through `Overlay`,
/// and the sync engine sends it, one at a time, oldest first. Each change
/// sets a value rather than flipping it (`complete` and `uncomplete`, not
/// "toggle"), so that applying it to a snapshot that already has it changes
/// nothing: a refresh can land before or after the server acts, and the
/// row shows the same.
public struct PendingOperation: Identifiable, Hashable, Sendable {
    /// Names this operation in the queue, so that the one that succeeded is
    /// the one removed, even when two are alike.
    public let id: UUID
    /// What to do. Settable inside `TodoCore` only: a create records the
    /// task Graph made for it (`Change.create`), so that a retry sends only
    /// what is left.
    public internal(set) var change: Change
    /// When the person acted. A task created here gets it as its creation
    /// date; the outbox gives up an operation 24 hours after it (§4.6).
    public let date: Date

    public enum Change: Hashable, Sendable {
        /// Tick the task (Graph's `status`). The list is part of the address
        /// of a task in both APIs.
        case complete(taskID: String, listID: String)
        /// Untick it.
        case uncomplete(taskID: String, listID: String)
        /// A new task for My Day, with the title the person typed. Until the
        /// server has created it, the panel shows it under `localID`, a
        /// temporary ID (`PendingOperation.create(title:at:)`).
        ///
        /// Two steps (§4.6): Graph creates the task in the default list,
        /// then Substrate puts it at the top of My Day. `created` is `nil`
        /// until the first step has worked, then the task Graph made: a
        /// retry sends the second step only, and never creates the task
        /// twice.
        case create(localID: String, title: String, created: TaskAddress? = nil)
        /// Put a task into My Day (Substrate's `CommittedDay`, at the top:
        /// decision 27). Nothing queues it in V1, where it is the second
        /// step of a create; the engine can send it for a task of any list.
        case addToMyDay(taskID: String, listID: String)
    }

    /// - Parameter date: now, from the caller's clock.
    public init(_ change: Change, at date: Date, id: UUID = UUID()) {
        self.id = id
        self.change = change
        self.date = date
    }

    /// The creation of a task titled `title`, under a new temporary ID.
    public static func create(title: String, at date: Date) -> PendingOperation {
        PendingOperation(.create(localID: temporaryTaskID(), title: title), at: date)
    }

    /// The ID of the task this operation changes, or creates: for a create,
    /// the server's once it has one, the temporary one before.
    public var taskID: String {
        switch change {
        case .complete(let taskID, _), .uncomplete(let taskID, _), .addToMyDay(let taskID, _):
            taskID
        case .create(let localID, _, let created):
            created?.taskID ?? localID
        }
    }

    /// Whether the task this operation changes existed on Microsoft's side
    /// when it was sent, so that a 404 means another device deleted it. Not
    /// a create whose first step has not worked yet: there, a 404 is about
    /// the list, and there is no task to lose.
    var changesExistingTask: Bool {
        switch change {
        case .complete, .uncomplete, .addToMyDay: true
        case .create(_, _, let created): created != nil
        }
    }

    /// This operation, aimed at `address` if it was aimed at the task the
    /// panel showed under `localID`: the server has created that task.
    func retargeted(from localID: String, to address: TaskAddress) -> PendingOperation {
        var operation = self
        switch change {
        case .complete(localID, _):
            operation.change = .complete(taskID: address.taskID, listID: address.listID)
        case .uncomplete(localID, _):
            operation.change = .uncomplete(taskID: address.taskID, listID: address.listID)
        case .addToMyDay(localID, _):
            operation.change = .addToMyDay(taskID: address.taskID, listID: address.listID)
        case .complete, .uncomplete, .addToMyDay, .create:
            break
        }
        return operation
    }

    /// A temporary ID that can never be one of Microsoft's: theirs are made
    /// of letters, digits, `-`, `_` and `=` only (PLAN.md G17), and this one
    /// holds a colon.
    static func temporaryTaskID() -> String {
        "local:\(UUID().uuidString)"
    }
}

/// Where a task lives on Microsoft's side: its ID and its list's ID. Both
/// APIs name a task by the two (`/lists/{listId}/tasks/{taskId}`,
/// `/taskfolders/{listId}/tasks/{taskId}`).
public struct TaskAddress: Hashable, Sendable {
    public let taskID: String
    public let listID: String

    public init(taskID: String, listID: String) {
        self.taskID = taskID
        self.listID = listID
    }
}
