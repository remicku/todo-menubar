import SwiftUI
import TodoCore

/// The rows of the settings' Display section (PLAN.md §3.3): where today's
/// tasks come from, where new tasks go, and what the panel and the menu bar
/// show. Each control changes `Preferences`, which keeps it for the next
/// launch; the panel and the icon read it, and `AppEnvironment` hands what
/// concerns a refresh to the sync engine, so each change shows at once.
struct DisplayRows: View {
    /// `@Bindable` turns the properties of an `@Observable` object into
    /// bindings (`$preferences.showsCompletedTasks`), which the controls
    /// read and write.
    @Bindable var preferences: Preferences
    /// The account's lists, as the settings last read them (`AccessCheck`);
    /// `nil` until then, while signed out, or when Graph failed.
    let lists: [TaskList]?

    var body: some View {
        // The sync engine reads the other source at once (`AppEnvironment`);
        // the panel's title follows the tasks.
        Picker("Today's tasks", selection: $preferences.todaySource) {
            Text("My Day (To Do)", comment: "Where today's tasks come from: Microsoft To Do's My Day view.")
                .tag(TodaySource.myDay)
            Text("Due today and overdue", comment: "Where today's tasks come from: the tasks whose due date is today or earlier.")
                .tag(TodaySource.dueDate)
        }
        .pickerStyle(.radioGroup)

        Picker("New tasks go to", selection: newTaskListID) {
            // The default list first, under the app's own name for it
            // (decision 32): Graph names it in the account's language.
            Text("Tasks", comment: "The name of Microsoft To Do's built-in default list, as the To Do apps write it in this language.")
                .tag(String?.none)
            ForEach(otherLists) { list in
                // A list's name is data: never translated.
                Text(verbatim: list.name)
                    .tag(String?.some(list.id))
            }
        }

        Toggle("Include tasks due today", isOn: $preferences.includesDueTasks)
            // Listing the tasks by due date shows them anyway.
            .disabled(preferences.todaySource == .dueDate)
        Toggle("Show completed tasks", isOn: $preferences.showsCompletedTasks)
        Toggle("Show the remaining count in the menu bar", isOn: $preferences.showsCountInMenuBar)
    }

    /// The lists the picker offers besides the default one: those the
    /// person made, by name, as in a Finder list. The flagged emails are
    /// not offered: To Do adds no task there.
    ///
    /// Before the lists are read, the list chosen earlier stands alone,
    /// under the name it had when it was chosen: the picker shows the
    /// choice at once.
    private var otherLists: [TaskList] {
        guard let lists else {
            return preferences.newTaskList.map { [$0] } ?? []
        }
        return lists
            .filter { $0.wellKnown == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The chosen list's ID, `nil` for the default list. A chosen list the
    /// lists read no longer hold (deleted on the phone) shows as the default
    /// list, where new tasks then go (`GraphAPI.newTaskListID(chosen:)`).
    private var newTaskListID: Binding<String?> {
        Binding {
            guard let chosen = preferences.newTaskList else { return nil }
            if let lists, !lists.contains(where: { $0.id == chosen.id }) {
                return nil
            }
            return chosen.id
        } set: { id in
            // Kept with its name, for the next time the settings open.
            preferences.newTaskList = id.flatMap { id in otherLists.first { $0.id == id } }
        }
    }
}
