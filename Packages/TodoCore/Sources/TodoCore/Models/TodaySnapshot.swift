import Foundation

/// What "today" held at one moment: the result of one refresh (PLAN.md §4.4).
///
/// The panel shows the last one at once, but it is never a source of truth:
/// the next refresh replaces it whole (decision 3).
public struct TodaySnapshot: Hashable, Sendable {
    /// The day the tasks were asked for. A snapshot of a day other than today
    /// is stale (§4.5).
    public let day: LocalDay
    /// Open and completed tasks, in the order the provider gives them (§4.4).
    public let tasks: [TodoTask]
    /// Where the tasks came from.
    public let source: Source
    /// When the answer arrived.
    public let fetchedAt: Date

    public enum Source: Hashable, Sendable {
        /// My Day, read through the undocumented feed (Mode A), with the tasks
        /// due today added from Graph.
        case myDay
        /// The official fallback: the open tasks due today or earlier, from
        /// Graph (Mode B).
        case dueDate
    }
}
