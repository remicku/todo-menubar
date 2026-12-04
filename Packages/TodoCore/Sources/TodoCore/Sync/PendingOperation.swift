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
    public let change: Change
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
        case create(localID: String, title: String)
        /// Put a task into My Day (Substrate's `CommittedDay`, at the top:
        /// decision 27). In V1, only the second half of a create (§4.6).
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
    /// the temporary one.
    public var taskID: String {
        switch change {
        case .complete(let taskID, _), .uncomplete(let taskID, _), .addToMyDay(let taskID, _):
            taskID
        case .create(let localID, _):
            localID
        }
    }

    /// A temporary ID that can never be one of Microsoft's: theirs are made
    /// of letters, digits, `-`, `_` and `=` only (PLAN.md G17), and this one
    /// holds a colon.
    static func temporaryTaskID() -> String {
        "local:\(UUID().uuidString)"
    }
}
