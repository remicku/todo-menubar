import SwiftUI

/// What the list area says when My Day has no task at all (PLAN.md §3.1),
/// above the add field (`AddTaskField`) it points to.
struct EmptyMyDay: View {
    /// The panel lists the tasks due today and overdue instead of My Day
    /// (step 6.2): none is due, which is no news about My Day.
    var listsByDueDate = false

    var body: some View {
        VStack(spacing: 4) {
            if listsByDueDate {
                Text("No tasks for today.", comment: "The panel, while it lists the tasks due today and overdue instead of My Day, when no task is due.")
            } else {
                Text("My Day is empty.", comment: "The panel when Microsoft To Do's My Day view holds no task today.")
            }
            Text("Add your first task below.", comment: "Second line of the panel when My Day holds no task today: the field to add a task is just below.")
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }
}

/// Above the completed tasks when none is left open (PLAN.md §3.1).
struct AllDone: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle")
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("All done for today!", comment: "The panel when every task of today is completed.")
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

#Preview("My Day is empty") {
    EmptyMyDay()
        .frame(width: 340, height: 160)
}

#Preview("Nothing due") {
    EmptyMyDay(listsByDueDate: true)
        .frame(width: 340, height: 160)
}

#Preview("All done") {
    AllDone()
        .frame(width: 340)
}
