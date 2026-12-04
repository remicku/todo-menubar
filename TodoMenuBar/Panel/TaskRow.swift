import SwiftUI
import TodoCore

/// One task in the panel (PLAN.md §3.1): the checkbox, the title, the star,
/// and a second line with the due day, the reminder and the list when there
/// is something to show.
///
/// The checkbox ticks and unticks the task. A click on the title opens To
/// Do in step 6.5, and the star stays display-only in V1.
struct TaskRow: View {
    let task: TodoTask
    /// What the second line shows, computed in `TodoCore` (`TaskDetails`).
    let details: TaskDetails
    /// The day of the person at the Mac, for "Due yesterday", "Due today"…
    let today: LocalDay
    /// Called when the checkbox is clicked; the panel ticks or unticks.
    let toggle: () -> Void

    private let dayText = DayText(locale: AppConfig.interfaceLocale, calendar: .current)
    private let timeText = TimeText(locale: AppConfig.interfaceLocale, calendar: .current)

    init(task: TodoTask, list: TaskList?, today: LocalDay, toggle: @escaping () -> Void) {
        self.task = task
        self.today = today
        self.toggle = toggle
        details = TaskDetails(task: task, list: list, today: today, calendar: .current)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            checkbox
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    // A `String`, not a literal: shown as Microsoft returns
                    // it, never looked up in the string catalog.
                    Text(task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(3)
                    if !details.isEmpty {
                        detailLine
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Completed tasks have no star in the mockup.
                if !task.isCompleted {
                    star
                }
            }
            // VoiceOver reads the task as one item, the title then the
            // details, after the checkbox, which is a button of its own.
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }

    // MARK: Parts

    /// A circle, filled with a check once the task is completed: a click
    /// ticks or unticks the task (§3.1).
    private var checkbox: some View {
        Button(action: toggle) {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(task.isCompleted ? Color.accentColor : .secondary)
                .imageScale(.large)
                // The whole circle takes the click, not only its stroke.
                .contentShape(Circle())
        }
        // The image alone, without a button's bezel.
        .buttonStyle(.plain)
        // VoiceOver reads the label, and a pointer that rests on the circle
        // shows it as a tooltip.
        .accessibilityLabel(checkboxLabel)
        .help(checkboxLabel)
    }

    /// What a click on the checkbox does, in words.
    private var checkboxLabel: Text {
        task.isCompleted
            ? Text("Mark as not completed", comment: "Tooltip and VoiceOver label of the checkbox of a completed task: a click opens the task again.")
            : Text("Mark as completed", comment: "Tooltip and VoiceOver label of the checkbox of an open task: a click completes the task.")
    }

    /// Filled for an important task, as in To Do; display-only (§3.1).
    @ViewBuilder
    private var star: some View {
        if task.importance == .high {
            Image(systemName: "star.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel(Text("Important", comment: "VoiceOver label of the star on a task marked as important in Microsoft To Do."))
        } else {
            Image(systemName: "star")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }

    /// "Due yesterday · 🔔 2:00 PM · School": the parts that exist, in that
    /// order (§3.1), with a dot between two of them.
    private var detailLine: some View {
        HStack(spacing: 4) {
            ForEach(Array(parts.enumerated()), id: \.element) { index, part in
                if index > 0 {
                    Text(verbatim: "·")
                }
                view(for: part)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// One piece of the second line.
    private enum Part: Hashable {
        case due(LocalDay, isOverdue: Bool)
        case reminderTime(Date)
        case reminderDay(LocalDay)
        case list(TaskList)
    }

    private var parts: [Part] {
        var parts: [Part] = []
        if let dueDay = details.dueDay {
            parts.append(.due(dueDay, isOverdue: details.isOverdue))
        }
        switch details.reminder {
        case .today(let date): parts.append(.reminderTime(date))
        case .later(let day): parts.append(.reminderDay(day))
        case nil: break
        }
        if let list = details.list {
            parts.append(.list(list))
        }
        return parts
    }

    @ViewBuilder
    private func view(for part: Part) -> some View {
        switch part {
        case .due(let day, let isOverdue):
            // "Due yesterday", "Due today", "Due Fri, Nov 20": the words for
            // the day come from the system's formatter (`DayText`).
            Text("Due \(dayText.relative(day, today: today))", comment: "Second line of a task: when it is due. %@ is \"yesterday\", \"today\", \"tomorrow\" or a short date such as \"Fri, Nov 20\".")
                .foregroundStyle(isOverdue ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                // The due day keeps its width; the list name gives way first.
                .layoutPriority(2)
        case .reminderTime(let date):
            reminder(timeText.time(date))
        case .reminderDay(let day):
            reminder(dayText.relative(day, today: today))
        case .list(let list):
            listName(list)
                .truncationMode(.tail)
        }
    }

    /// The bell and when it rings, close together (a `Label` leaves a wide
    /// gap). The bell is SF Symbols' own, which VoiceOver reads as a word of
    /// the system's language.
    private func reminder(_ when: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "bell")
                .imageScale(.small)
            Text(verbatim: when)
        }
        .layoutPriority(1)
    }

    /// Microsoft's name for a list, except for the flagged emails, which the
    /// app names in the UI language (decision 32, G14). The default list is
    /// never shown (`TaskDetails`).
    private func listName(_ list: TaskList) -> Text {
        if list.wellKnown == .flaggedEmails {
            Text("Flagged email", comment: "The name of Microsoft To Do's built-in list of emails flagged in Outlook, as the To Do apps write it in this language.")
        } else {
            // A list's name is data: never translated.
            Text(verbatim: list.name)
        }
    }
}

#Preview("Rows") {
    // Made-up tasks: real titles and list names never go into the repository.
    let today = LocalDay(date: .now, calendar: .current)
    let school = TaskList(id: "list-school", name: "School", wellKnown: nil)
    func task(_ title: String, completed: Bool = false, important: Bool = false, due: Int? = nil, reminder: Date? = nil, list: String = "list-tasks") -> TodoTask {
        TodoTask(
            id: title, listID: list, title: title, isCompleted: completed, importance: important ? .high : .normal,
            dueDay: due.map { today.advanced(by: $0) }, reminderDate: reminder, isReminderOn: reminder != nil,
            createdAt: nil, myDayOrder: nil, isRecurring: false, isInMyDay: true
        )
    }
    return VStack(alignment: .leading, spacing: 0) {
        TaskRow(task: task("Hand in the compilers assignment", due: -1, list: school.id), list: school, today: today) {}
        TaskRow(task: task("Email the internship supervisor", important: true, due: 0, reminder: .now), list: nil, today: today) {}
        TaskRow(task: task("Book a doctor's appointment"), list: nil, today: today) {}
        TaskRow(task: task("Buy coffee", completed: true), list: nil, today: today) {}
    }
    .frame(width: 340)
    .padding(.vertical)
}
