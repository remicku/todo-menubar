import Foundation

/// My Day, the one part of To Do that Graph does not offer (PLAN.md G1, §4.2).
///
/// The app's only implementation, `SubstrateMyDayService`, goes through the
/// undocumented endpoint. Nothing else in the app knows where My Day comes
/// from: if Microsoft changes or closes that endpoint (risk 1), another
/// implementation takes its place, or the app falls back to due dates (§4.4).
///
/// Two calls, the read (step 3.4) and the write (step 4.3): the whole of the
/// undocumented surface (`CLAUDE.md`).
public protocol MyDayService: Sendable {
    /// The tasks of My Day on `day`, completed ones included. `day` is the
    /// local day, never the UTC one (S5).
    func tasks(for day: LocalDay) async throws -> [TodoTask]

    /// Puts the task `taskID` of the list `listID` into My Day on `day`, or
    /// takes it out with `day: nil`. `order` is My Day's sort key
    /// (`CommittedOrder`, S4), larger first: set when adding, so that the
    /// task goes to the top (decision 27).
    ///
    /// - Throws: `APIError.status(404)` when the task no longer exists; else
    ///   what `AuthorizedClient` throws, which `RetryPolicy` sorts.
    func setMyDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws
}
