import Foundation
import Testing
import TodoCore

@Suite("Second line of a task's row")
struct TaskDetailsTests {

    // MARK: Due day

    @Test("A day before today is overdue for an open task", arguments: [
        (-1, true), (-30, true), (0, false), (1, false),
    ])
    func overdue(offset: Int, isOverdue: Bool) throws {
        let today = try day(2026, 11, 14)
        let details = try details(of: task(dueDay: today.advanced(by: offset)), today: today)
        #expect(details.dueDay == today.advanced(by: offset))
        #expect(details.isOverdue == isOverdue)
    }

    @Test("A completed task is never overdue")
    func completedNotOverdue() throws {
        let today = try day(2026, 11, 14)
        let details = try details(of: task(completed: true, dueDay: today.advanced(by: -1)), today: today)
        #expect(details.dueDay == today.advanced(by: -1))
        #expect(!details.isOverdue)
    }

    @Test("No due day, nothing to show")
    func nothing() throws {
        let details = try details(of: task(), today: day(2026, 11, 14))
        #expect(details.dueDay == nil)
        #expect(!details.isOverdue)
        #expect(details.isEmpty)
    }

    // MARK: Reminder

    @Test("A reminder of today shows its time, even once it has rung")
    func reminderToday() throws {
        let today = try day(2026, 11, 14)
        for time in ["2026-11-13T23:30:00Z", "2026-11-14T13:00:00Z", "2026-11-14T22:59:00Z"] {
            // 00:30, 14:00 and 23:59 in Paris.
            let date = try instant(time)
            let details = try details(of: task(reminder: date), today: today)
            #expect(details.reminder == .today(date))
            #expect(!details.isEmpty)
        }
    }

    @Test("A reminder of a later day shows that day, counted in the Mac's time zone")
    func reminderLater() throws {
        let today = try day(2026, 11, 14)
        // 00:30 on the 15th in Paris, still the 14th in UTC.
        let details = try details(of: task(reminder: instant("2026-11-14T23:30:00Z")), today: today)
        #expect(details.reminder == .later(today.advanced(by: 1)))
    }

    @Test("A reminder that rang on an earlier day is not shown")
    func reminderPast() throws {
        let today = try day(2026, 11, 14)
        // 23:30 on the 13th in Paris; and months before, as in the M0 feed.
        for time in ["2026-11-13T22:30:00Z", "2026-09-10T07:00:00Z"] {
            let details = try details(of: task(reminder: instant(time)), today: today)
            #expect(details.reminder == nil)
            #expect(details.isEmpty)
        }
    }

    @Test("A reminder that is off, or has no date, is not shown")
    func reminderOff() throws {
        let today = try day(2026, 11, 14)
        let off = try details(of: task(reminder: instant("2026-11-14T13:00:00Z"), reminderOn: false), today: today)
        #expect(off.reminder == nil)
        let noDate = try details(of: task(reminderOn: true), today: today)
        #expect(noDate.reminder == nil)
    }

    @Test("A reminder the app cannot place is not shown, without a crash")
    func reminderOutOfRange() throws {
        // About year 14 700: no `LocalDay` has it.
        let far = Date(timeIntervalSinceReferenceDate: 400_000_000_000)
        let details = try details(of: task(reminder: far), today: day(2026, 11, 14))
        #expect(details.reminder == nil)
    }

    // MARK: List

    @Test("The default list is not named; the others are")
    func list() throws {
        let today = try day(2026, 11, 14)
        let mine = TaskList(id: "fake-id-0002", name: "List A", wellKnown: nil)
        let flagged = TaskList(id: "fake-id-0003", name: "Flagged Emails", wellKnown: .flaggedEmails)
        let tasks = TaskList(id: "fake-id-0001", name: "Tâches", wellKnown: .defaultList)
        #expect(try details(of: task(), list: mine, today: today).list == mine)
        #expect(try details(of: task(), list: flagged, today: today).list == flagged)
        #expect(try details(of: task(), list: tasks, today: today).list == nil)
        #expect(try details(of: task(), list: tasks, today: today).isEmpty)
        #expect(try details(of: task(), list: nil, today: today).list == nil)
    }

    // MARK: Helpers

    /// A task with only what the second line reads.
    private func task(
        completed: Bool = false,
        dueDay: LocalDay? = nil,
        reminder: Date? = nil,
        reminderOn: Bool? = nil
    ) -> TodoTask {
        TodoTask(
            id: "fake-id-0100", listID: "fake-id-0001", title: "Task 1", isCompleted: completed,
            importance: .normal, dueDay: dueDay, reminderDate: reminder,
            isReminderOn: reminderOn ?? (reminder != nil), createdAt: nil, myDayOrder: nil,
            isRecurring: false, isInMyDay: true
        )
    }

    /// The details as the panel computes them, on a Mac in Paris.
    private func details(of task: TodoTask, list: TaskList? = nil, today: LocalDay) throws -> TaskDetails {
        TaskDetails(task: task, list: list, today: today, calendar: try calendar("Europe/Paris"))
    }
}
