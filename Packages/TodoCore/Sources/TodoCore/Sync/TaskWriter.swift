import Foundation

/// The official writes the sync engine sends for the pending operations
/// (PLAN.md §4.6). The app's is `GraphAPI`; tests pass a fake that answers
/// what they say, so that the engine's handling of each answer is tested
/// without HTTP.
///
/// My Day is not here: Graph knows nothing of it (G1). The engine puts a
/// task in My Day through `MyDayService`, or, in the official fallback,
/// gives it today's date here (`setDueDay`).
public protocol TaskWriter: Sendable {
    /// Ticks the task (`true`) or unticks it (`false`).
    ///
    /// - Throws: what `AuthorizedClient` throws; `RetryPolicy` says what it
    ///   means. `APIError.status(404)`: the task no longer exists.
    func setCompleted(_ isCompleted: Bool, taskID: String, listID: String) async throws

    /// Gives the task the due date `day`: the second step of a create while
    /// the panel lists tasks by due date instead of My Day (§4.4, step 6.2).
    ///
    /// - Throws: what `AuthorizedClient` throws. `APIError.status(404)`: the
    ///   task no longer exists.
    func setDueDay(_ day: LocalDay, taskID: String, listID: String) async throws

    /// Creates an open task titled `title` in the list `listID` (§4.6, step
    /// 6.3), and returns where it is. `nil`, or a list the account no longer
    /// has: the default list.
    ///
    /// - Throws: what `AuthorizedClient` throws. Not safe to call again after
    ///   a failure that `RetryPolicy.mayHaveBeenApplied(_:)` cannot rule
    ///   out: the task may exist already, and `findTask` looks for it.
    func createTask(title: String, inList listID: String?) async throws -> TaskAddress

    /// The open task titled exactly `title` and created at `since` or later,
    /// in the list `createTask(title:inList:)` puts a task asked for `listID`
    /// into, if there is one: the task an earlier create may have made
    /// without the app learning it (§4.6). The first one found, if several
    /// are.
    ///
    /// - Throws: what `AuthorizedClient` throws.
    func findTask(title: String, createdSince since: Date, inList listID: String?) async throws -> TaskAddress?
}

extension GraphAPI: TaskWriter {
    /// Two requests: the lists, to know whether the chosen list still
    /// exists, or the default list's ID; then the task. The lists are not
    /// kept: a create is rare, and a list deleted on the phone would be
    /// noticed only at the next read.
    public func createTask(title: String, inList listID: String?) async throws -> TaskAddress {
        let task = try await createTask(title: title, listID: newTaskListID(chosen: listID))
        return TaskAddress(taskID: task.id, listID: task.listID)
    }

    /// The lists, for the list a create would use (`newTaskListID(chosen:)`,
    /// the same rule as `createTask(title:inList:)`), then every open task
    /// of that list, compared here: Graph's filter on the status is the one
    /// M0 checked (G10), and a filter on the title or on the creation date
    /// was not tried. A task Graph sent no creation date for never matches:
    /// the app cannot tell that it is recent.
    public func findTask(title: String, createdSince since: Date, inList listID: String?) async throws -> TaskAddress? {
        let listID = try await newTaskListID(chosen: listID)
        let task = try await openTasks(listID: listID).first { task in
            task.title == title && task.createdAt.map { $0 >= since } == true
        }
        return task.map { TaskAddress(taskID: $0.id, listID: $0.listID) }
    }
}
