import Foundation

/// A task as the app shows it, whichever API it came from (PLAN.md §4.2).
///
/// `Substrate/SubstrateDTO.swift` builds it from the My Day feed and
/// `Net/GraphDTO.swift` from Graph: nothing here depends on either wire
/// format. The title is kept as Microsoft returns it; the app shows it and
/// never translates it (§3.5).
///
/// `Codable` for the snapshot cache (`Sync/SnapshotStore.swift`): the file
/// uses these property names, so renaming one makes the old cache unreadable,
/// which only costs it (the store deletes it, the next refresh writes another).
public struct TodoTask: Identifiable, Hashable, Sendable, Codable {
    /// The same value in both APIs (PLAN.md S1). It changes when the task
    /// moves to another list (G6).
    public let id: String
    /// The list the task is in: a `TaskList.id`.
    public let listID: String
    public let title: String
    /// `var`, like `isInMyDay`, so that `Overlay` can show a pending
    /// operation on a copy; outside `TodoCore` both are read-only.
    public internal(set) var isCompleted: Bool
    public let importance: Importance
    /// The day the task is due, `nil` without a due date. The two APIs write
    /// it differently and both give the same day (G12, decision 31).
    public let dueDay: LocalDay?
    /// When the reminder rings, if a date is set. The panel shows its time
    /// only when `isReminderOn` (§3.1).
    public let reminderDate: Date?
    public let isReminderOn: Bool
    /// When the task was created, `nil` if Microsoft sent no date the app can
    /// read. Tasks without `myDayOrder` are listed oldest first (§4.4).
    public let createdAt: Date?
    /// My Day's sort key, `CommittedOrder` (PLAN.md S4): a date used as a
    /// number, larger first. `nil` when the task has none, which is always
    /// the case for a task read from Graph.
    public let myDayOrder: Date?
    /// One occurrence of a recurring task (G16).
    public let isRecurring: Bool
    /// `true` for a task of My Day. `false` for a task shown only because it
    /// is due today, which the feed leaves out and the app adds from Graph
    /// (S10, decision 24), and for the tasks of the official fallback (§4.4).
    public internal(set) var isInMyDay: Bool

    /// The star of To Do is `high`; the other two look the same. The raw
    /// values are the cache's: it writes `"high"`, not a nested object.
    public enum Importance: String, Hashable, Sendable, Codable {
        case low, normal, high
    }

    /// Public so that the app's SwiftUI previews can show made-up tasks; the
    /// tasks the app shows come from the two mappings. Swift writes this
    /// initializer by itself, but only for the module (`internal`).
    public init(
        id: String,
        listID: String,
        title: String,
        isCompleted: Bool,
        importance: Importance,
        dueDay: LocalDay?,
        reminderDate: Date?,
        isReminderOn: Bool,
        createdAt: Date?,
        myDayOrder: Date?,
        isRecurring: Bool,
        isInMyDay: Bool
    ) {
        self.id = id
        self.listID = listID
        self.title = title
        self.isCompleted = isCompleted
        self.importance = importance
        self.dueDay = dueDay
        self.reminderDate = reminderDate
        self.isReminderOn = isReminderOn
        self.createdAt = createdAt
        self.myDayOrder = myDayOrder
        self.isRecurring = isRecurring
        self.isInMyDay = isInMyDay
    }
}
