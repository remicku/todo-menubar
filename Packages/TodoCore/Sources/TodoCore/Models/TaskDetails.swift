import Foundation

/// What the second line of a task's row shows (design.md §3.1): the due day,
/// the reminder, the list. Values only: the app writes the words, in the UI
/// language (decision 18). Every field is `nil` when there is nothing to
/// show, and the row then has no second line (`isEmpty`).
public struct TaskDetails: Hashable, Sendable {
    /// The day the task is due.
    public let dueDay: LocalDay?
    /// Due before today and still open: the panel shows the due day in red.
    /// A completed task is never overdue.
    public let isOverdue: Bool
    /// The reminder, when it is on and has not rung on an earlier day.
    public let reminder: Reminder?
    /// The task's list, shown by name unless it is the default list, which
    /// most tasks are in. The flagged-email list is kept: the app shows its
    /// own name for it (decision 32).
    public let list: TaskList?

    public enum Reminder: Hashable, Sendable {
        /// Rings today, at this time: the row shows the time ("2:00 PM").
        case today(Date)
        /// Rings on a later day: the row shows the day ("tomorrow").
        case later(LocalDay)
    }

    /// No due day, no reminder to show, no list name.
    public var isEmpty: Bool {
        dueDay == nil && reminder == nil && list == nil
    }

    /// - Parameters:
    ///   - list: the list `task` is in, as the snapshot knows it
    ///     (`TodaySnapshot.list(of:)`); `nil` when it does not.
    ///   - today: the day of the person at the Mac (`TodayStore.today`),
    ///     even when the snapshot shown is of an earlier day.
    ///   - calendar: its time zone gives the day the reminder rings on.
    public init(task: TodoTask, list: TaskList?, today: LocalDay, calendar: Calendar) {
        dueDay = task.dueDay
        isOverdue = !task.isCompleted && task.dueDay.map { $0 < today } == true
        reminder = Self.reminder(of: task, today: today, calendar: calendar)
        self.list = list?.wellKnown == .defaultList ? nil : list
    }

    /// A reminder that rang on an earlier day is not shown. Microsoft leaves
    /// it on after it rings (the reminders of the M0 feed rang months
    /// before the feed's day), and its time alone would read as today's.
    private static func reminder(of task: TodoTask, today: LocalDay, calendar: Calendar) -> Reminder? {
        guard task.isReminderOn, let date = task.reminderDate,
              // `nil` for a date outside the years 1 to 9999: no reminder
              // rather than a crash on a date the app cannot place.
              let day = LocalDay(validating: date, calendar: calendar)
        else { return nil }
        if day == today { return .today(date) }
        if day > today { return .later(day) }
        return nil
    }
}
