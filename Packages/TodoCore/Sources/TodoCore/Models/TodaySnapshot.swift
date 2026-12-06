import Foundation

/// What "today" held at one moment: the result of one refresh (PLAN.md §4.4).
///
/// The panel shows the last one at once, but it is never a source of truth:
/// the next refresh replaces it whole (decision 3). `Codable`: the last one
/// is kept in `snapshot.json` (`SnapshotStore`) for the next launch (§4.5).
public struct TodaySnapshot: Hashable, Sendable, Codable {
    /// The day the tasks were asked for. A snapshot of a day other than today
    /// is stale (§4.5).
    public let day: LocalDay
    /// The open tasks in the order of My Day, then the completed ones (§4.4).
    public let tasks: [TodoTask]
    /// The lists that `tasks` belong to, as far as the app knows them: a row
    /// shows its list's name (§3.1), and the cache keeps them so that the
    /// names are there at launch (step 3.5). A task whose list the app does
    /// not know has none here.
    public let lists: [TaskList]
    /// Where the tasks came from.
    public let source: Source
    /// When the answer arrived. With the tasks due today added later, still
    /// the time of the answer that defines the day: the feed's in Mode A.
    public let fetchedAt: Date

    /// Where the tasks came from, and why: the panel's title and its banner
    /// follow it (§3.1). The cache keeps it, so that a launch shows what the
    /// tasks on screen are until the first refresh.
    public enum Source: String, Hashable, Sendable, Codable {
        /// My Day, read through the undocumented feed (Mode A), with the tasks
        /// due today added from Graph.
        case myDay
        /// The official source: the open tasks due today or earlier, from
        /// Graph (Mode B, `DueDateProvider`), chosen in the settings.
        case dueDate
        /// The same official source, standing in for My Day, which could not
        /// be read (the automatic fallback of §4.4, step 6.2): the panel says
        /// so in a banner.
        case dueDateFallback

        /// Whether these are the tasks of My Day, as opposed to tasks listed
        /// by their due date.
        public var isMyDay: Bool {
            self == .myDay
        }
    }

    /// Public for the app's SwiftUI previews, like `TodoTask.init`.
    public init(day: LocalDay, tasks: [TodoTask], lists: [TaskList], source: Source, fetchedAt: Date) {
        self.day = day
        self.tasks = tasks
        self.lists = lists
        self.source = source
        self.fetchedAt = fetchedAt
    }

    /// The list `task` belongs to, if the snapshot knows it.
    public func list(of task: TodoTask) -> TaskList? {
        lists.first { $0.id == task.listID }
    }

    /// The same snapshot with another `source`: the sync engine says why it
    /// read the official source (chosen, or in place of My Day), which the
    /// provider cannot know.
    func labelled(_ source: Source) -> TodaySnapshot {
        TodaySnapshot(day: day, tasks: tasks, lists: lists, source: source, fetchedAt: fetchedAt)
    }
}
