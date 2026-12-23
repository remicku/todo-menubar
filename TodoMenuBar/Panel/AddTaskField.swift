import SwiftUI

/// "＋ Add a task" under the list (design.md §3.1): Return adds the task to My
/// Day, the field clears and keeps the focus for the next one.
///
/// The panel passes `add`, which is `TodayStore.add(title:)`, as the
/// quick-add popup does: it makes the title one line, refuses an empty one,
/// and says whether it added a task, so that a blank Return leaves the
/// field as it is.
struct AddTaskField: View {
    /// Adds a task titled with the text; `false` when there was nothing to
    /// add.
    let add: (String) -> Bool

    @State private var title = ""
    /// Whether the field has the keyboard. Set again after Return, so that
    /// the next task can be typed at once.
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // The plus sits where the rows have their checkbox: drawn over an
            // invisible copy of the checkbox's circle, it takes exactly its
            // width, whatever the text size, and the field lines up with the
            // titles above.
            Image(systemName: "circle")
                .imageScale(.large)
                .hidden()
                .overlay {
                    Image(systemName: "plus")
                        .imageScale(.large)
                        .foregroundStyle(Color.accentColor)
                }
                .accessibilityHidden(true)
            // `prompt` is the grey text shown while the field is empty; the
            // label is what VoiceOver reads. Both take a `Text`, the only way
            // to give translators a comment (design.md P18).
            TextField(text: $title, prompt: Text("Add a task", comment: "Placeholder of the field at the bottom of the panel that adds a task to My Day.")) {
                Text("Add a task", comment: "Placeholder of the field at the bottom of the panel that adds a task to My Day.")
            }
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit {
                if add(title) {
                    title = ""
                }
                isFocused = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

#Preview {
    AddTaskField { _ in true }
        .frame(width: 340)
}
