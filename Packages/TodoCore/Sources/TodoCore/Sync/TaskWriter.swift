import Foundation

/// The writes the sync engine sends for the pending operations (PLAN.md
/// §4.6). The app's is `GraphAPI`; tests pass a fake that answers what they
/// say, so that the engine's handling of each answer is tested without HTTP.
///
/// Step 4.3 adds the creation of a task and the change of My Day.
public protocol TaskWriter: Sendable {
    /// Ticks the task (`true`) or unticks it (`false`).
    ///
    /// - Throws: what `AuthorizedClient` throws; `RetryPolicy` says what it
    ///   means. `APIError.status(404)`: the task no longer exists.
    func setCompleted(_ isCompleted: Bool, taskID: String, listID: String) async throws
}

extension GraphAPI: TaskWriter {}
