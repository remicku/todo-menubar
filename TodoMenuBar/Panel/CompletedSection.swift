import SwiftUI
import TodoCore

/// "⌄ Completed (2)" and the completed tasks under it (PLAN.md §3.1),
/// collapsed until the person opens it.
struct CompletedSection: View {
    /// The completed tasks, in the order the snapshot has them (§4.4).
    let tasks: [TodoTask]
    /// The list of each task, for its row.
    let list: (TodoTask) -> TaskList?
    let today: LocalDay
    /// Kept by the panel, so that the section stays as it was left.
    @Binding var isExpanded: Bool
    /// Why the last change to a task did not reach Microsoft, if it did not.
    let failure: (TodoTask) -> ChangeFailure?
    /// Sends again a change Microsoft refused (a row's "Retry").
    let retry: (TodoTask) -> Void
    /// Unticks a task: the panel moves it back among the open ones.
    let untick: (TodoTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The system's disclosure triangle, which VoiceOver reads as
            // collapsed or expanded. The rows are drawn below it rather than
            // inside it: inside, macOS indents them and spaces them out, and
            // they would no longer line up with the open tasks.
            DisclosureGroup(isExpanded: $isExpanded) {
            } label: {
                Text("Completed (\(tasks.count))", comment: "Title of the section of today's completed tasks. %lld is how many.")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)

            if isExpanded {
                ForEach(tasks) { task in
                    TaskRow(task: task, list: list(task), today: today, failure: failure(task)) {
                        retry(task)
                    } toggle: {
                        untick(task)
                    }
                }
            }
        }
    }
}
