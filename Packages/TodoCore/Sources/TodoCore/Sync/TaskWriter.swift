import Foundation

/// The official writes the sync engine sends for the pending operations
/// (PLAN.md §4.6). The app's is `GraphAPI`; tests pass a fake that answers
/// what they say, so that the engine's handling of each answer is tested
/// without HTTP.
///
/// My Day is not here: Graph knows nothing of it (G1). The engine puts a
/// task in My Day through `MyDayService`.
public protocol TaskWriter: Sendable {
    /// Ticks the task (`true`) or unticks it (`false`).
    ///
    /// - Throws: what `AuthorizedClient` throws; `RetryPolicy` says what it
    ///   means. `APIError.status(404)`: the task no longer exists.
    func setCompleted(_ isCompleted: Bool, taskID: String, listID: String) async throws

    /// Creates an open task titled `title` in the default list (§4.6), and
    /// returns where it is.
    ///
    /// - Throws: what `AuthorizedClient` throws. Not safe to call again after
    ///   a timeout: the task may exist already (step 4.4 looks first).
    func createTask(title: String) async throws -> TaskAddress
}

extension GraphAPI: TaskWriter {
    /// Two requests: the lists, for the default list's ID, then the task.
    /// The ID is not kept: a create is rare, and step 6.3 lets the person
    /// choose the list, from lists the settings read anyway.
    public func createTask(title: String) async throws -> TaskAddress {
        let task = try await createTask(title: title, listID: defaultListID())
        return TaskAddress(taskID: task.id, listID: task.listID)
    }
}
