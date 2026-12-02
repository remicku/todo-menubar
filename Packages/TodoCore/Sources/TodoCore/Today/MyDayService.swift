import Foundation

/// My Day, the one part of To Do that Graph does not offer (PLAN.md G1, §4.2).
///
/// The app's only implementation, `SubstrateMyDayService`, goes through the
/// undocumented endpoint. Nothing else in the app knows where My Day comes
/// from: if Microsoft changes or closes that endpoint (risk 1), another
/// implementation takes its place, or the app falls back to due dates (§4.4).
///
/// Step 3.4 needs the read only. Step 4.3 adds the one write, `setMyDay`, the
/// second and last call of the undocumented surface (`CLAUDE.md`).
public protocol MyDayService: Sendable {
    /// The tasks of My Day on `day`, completed ones included. `day` is the
    /// local day, never the UTC one (S5).
    func tasks(for day: LocalDay) async throws -> [TodoTask]
}
