import Foundation

/// My Day through the undocumented To Do endpoint (PLAN.md §1.2, decision 2).
///
/// The only way into `Substrate/` from the rest of the app: `SubstrateAPI`
/// and its shapes are internal, and this type hands out `TodoTask` values
/// only (§4.2).
public struct SubstrateMyDayService: MyDayService {
    private let api: SubstrateAPI

    /// - Parameter client: the app's one `AuthorizedClient`, which sends the
    ///   Substrate token to `substrate.office.com` only.
    public init(client: AuthorizedClient) {
        api = SubstrateAPI(client: client)
    }

    /// The My Day feed of `day` (S5).
    ///
    /// - Throws: what `SubstrateAPI.myDayFeed(day:)` throws. `RetryPolicy`
    ///   sorts it: three structural failures in a row switch the app to the
    ///   official fallback (§4.4, step 6.2).
    public func tasks(for day: LocalDay) async throws -> [TodoTask] {
        try await api.myDayFeed(day: day)
    }

    /// `CommittedDay`, with `CommittedOrder` when adding (S7).
    ///
    /// - Throws: what `SubstrateAPI.setCommittedDay(_:order:taskID:listID:)`
    ///   throws.
    public func setMyDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws {
        try await api.setCommittedDay(day, order: order, taskID: taskID, listID: listID)
    }
}
