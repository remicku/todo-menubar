import SwiftUI
import TodoCore

/// One task in the panel (PLAN.md §3.1): the checkbox, the title, the star,
/// and a second line with the due day, the reminder and the list when there
/// is something to show. When Microsoft refused the last change made to
/// the task, a line under them says so, with "Retry" (§4.6, step 4.5).
///
/// The checkbox ticks and unticks the task. A click on the title, or on the
/// line under it, opens the To Do app on a search for the title (decision
/// 30, step 6.5), which the panel does, closing itself; the star stays
/// display-only in V1. The row the keyboard is on is tinted (`isSelected`,
/// step 6.1); Space ticks it and Return opens the search, which the panel
/// does too.
struct TaskRow: View {
    let task: TodoTask
    /// What the second line shows, computed in `TodoCore` (`TaskDetails`).
    let details: TaskDetails
    /// The day of the person at the Mac, for "Due yesterday", "Due today"…
    let today: LocalDay
    /// Why the last change to the task did not reach Microsoft, if it did
    /// not (`TodayStore.failure(of:)`).
    let failure: ChangeFailure?
    /// Whether the checkbox works: not on a new task Graph refused to
    /// create (`TodayStore.canChangeCompletion(of:)`).
    let canToggle: Bool
    /// Whether the keyboard is on this row (§3.1): the panel passes `true`
    /// only while its list has the keyboard.
    let isSelected: Bool
    /// Called by a click on the title; the panel opens the search in To Do
    /// and closes.
    let openInToDo: () -> Void
    /// Called by "Retry"; the panel sends the refused change again.
    let retry: () -> Void
    /// Called when the checkbox is clicked; the panel ticks or unticks.
    let toggle: () -> Void

    private let dayText = DayText(locale: AppConfig.interfaceLocale, calendar: .current)
    private let timeText = TimeText(locale: AppConfig.interfaceLocale, calendar: .current)

    init(
        task: TodoTask,
        list: TaskList?,
        today: LocalDay,
        failure: ChangeFailure? = nil,
        canToggle: Bool = true,
        isSelected: Bool = false,
        openInToDo: @escaping () -> Void = {},
        retry: @escaping () -> Void = {},
        toggle: @escaping () -> Void
    ) {
        self.task = task
        self.today = today
        self.failure = failure
        self.canToggle = canToggle
        self.isSelected = isSelected
        self.openInToDo = openInToDo
        self.retry = retry
        self.toggle = toggle
        details = TaskDetails(task: task, list: list, today: today, calendar: .current)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            checkbox
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    titleButton
                    // Completed tasks have no star in the mockup.
                    if !task.isCompleted {
                        star
                    }
                }
                // VoiceOver reads the task as one item, the title then the
                // details, after the checkbox, which is a button of its own.
                .accessibilityElement(children: .combine)
                // Pressing that item opens the search, as a click on the
                // title does. Said here rather than left to `.combine`.
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(searchHint)
                .accessibilityAction {
                    openInToDo()
                }
                // On that item, not on the whole row: on the row it would
                // reach the checkbox and "Retry" as well.
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                // Outside that item: "Retry" stays a button VoiceOver can press.
                if let failure {
                    failureLine(failure)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .selectionHighlight(isSelected)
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
        // A new task Graph refused exists nowhere yet: nothing to tick.
        .disabled(!canToggle)
        // VoiceOver reads the label, and a pointer that rests on the circle
        // shows it as a tooltip.
        .accessibilityLabel(checkboxLabel)
        .help(checkboxLabel)
    }

    /// The title and the line under it, up to the star: a click opens the
    /// To Do app on a search for the title (decision 30, step 6.5), as a
    /// click on a task opens it in To Do itself. The whole width takes the
    /// click, not only the letters, so that a short title is easy to hit.
    private var titleButton: some View {
        Button(action: openInToDo) {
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
            .contentShape(Rectangle())
        }
        // The text as it was, without a button's bezel.
        .buttonStyle(.plain)
        // The pointing hand of a link: the click leaves the panel for
        // another app.
        .pointerStyle(.link)
        // A pointer that rests on the title shows it as a tooltip.
        .help(searchHint)
    }

    /// What a click on the title does, in words.
    private var searchHint: Text {
        Text("Search for this task in To Do", comment: "Tooltip and VoiceOver hint of a task's title in the panel: a click opens the Microsoft To Do app on a search for that title. \"To Do\" is the app's name: keep it as is.")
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

    /// "⚠ Could not save · Retry", or "⚠ Not in My Day · Retry" for a new
    /// task My Day refused, which is in its list all the same.
    private func failureLine(_ failure: ChangeFailure) -> some View {
        HStack(spacing: 4) {
            Label {
                switch failure {
                case .notSaved:
                    Text("Could not save", comment: "Under a task: Microsoft refused the change made to it in the panel (a tick, a new task).")
                case .notInMyDay:
                    Text("Not in My Day", comment: "Under a new task: it was created in its list, but Microsoft To Do's My Day view refused it.")
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .imageScale(.small)
            }
            .foregroundStyle(failure == .notSaved ? Color.red : Color.orange)
            Text(verbatim: "·")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Button(action: retry) {
                Text("Retry", comment: "Button under a task whose change Microsoft refused: sends the change again.")
            }
            .buttonStyle(.link)
        }
        .font(.caption)
        .lineLimit(1)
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

extension View {
    /// The mark of the row the keyboard is on in the panel (§3.1, step
    /// 6.1): a rounded tint behind the whole row, inset from the panel's
    /// edges. A tint rather than the system's solid selection colour, on
    /// which the red of an overdue day and the blue of the checkbox would
    /// be hard to read.
    func selectionHighlight(_ isSelected: Bool) -> some View {
        background {
            if isSelected {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(0.18))
                    .padding(.horizontal, 6)
            }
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
        TaskRow(task: task("Email the internship supervisor", important: true, due: 0, reminder: .now), list: nil, today: today, isSelected: true) {}
        TaskRow(task: task("Book a doctor's appointment"), list: nil, today: today) {}
        TaskRow(task: task("Buy coffee", completed: true), list: nil, today: today) {}
    }
    .frame(width: 340)
    .padding(.vertical)
}

#Preview("Refused changes") {
    let today = LocalDay(date: .now, calendar: .current)
    func task(_ title: String, due: Int? = nil) -> TodoTask {
        TodoTask(
            id: title, listID: "list-tasks", title: title, isCompleted: false, importance: .normal,
            dueDay: due.map { today.advanced(by: $0) }, reminderDate: nil, isReminderOn: false,
            createdAt: nil, myDayOrder: nil, isRecurring: false, isInMyDay: true
        )
    }
    return VStack(alignment: .leading, spacing: 0) {
        TaskRow(task: task("Call the bank", due: 0), list: nil, today: today, failure: .notSaved) {}
        TaskRow(task: task("Water the plants"), list: nil, today: today, failure: .notSaved, canToggle: false) {}
        TaskRow(task: task("Buy stamps"), list: nil, today: today, failure: .notInMyDay) {}
    }
    .frame(width: 340)
    .padding(.vertical)
}
