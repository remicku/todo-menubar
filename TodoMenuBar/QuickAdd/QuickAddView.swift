import Observation
import SwiftUI

/// What the quick-add popup shows, kept by `QuickAddController` for the life
/// of the app: the popup has one view, made once, and the controller resets
/// it at each opening.
@Observable
final class QuickAddModel {
    /// The text of the field.
    var title = ""
    /// Goes up by one each time the popup takes the keyboard: the view then
    /// puts the cursor in the field. A count rather than a flag, so that
    /// each request is a change the view sees.
    var focusRequests = 0
}

/// The content of the quick-add popup (PLAN.md §3.2): a large field, and
/// under it what Return and Esc do.
///
/// Step 5.2 draws it and puts the cursor in the field; Return does nothing
/// yet. Step 5.3 makes Return add the task to My Day, shows "Added", and
/// replaces the field with "Sign in from Settings" while signed out.
struct QuickAddView: View {
    /// `@Bindable` gives the field a binding to the model's `title`.
    @Bindable var model: QuickAddModel
    /// Whether the field has the keyboard.
    @FocusState private var isFocused: Bool

    /// About the width of Spotlight's field (§3.2).
    static let width: CGFloat = 560

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                // `prompt` is the grey text shown while the field is empty;
                // the label is what VoiceOver reads (PLAN.md P18).
                TextField(text: $model.title, prompt: Text("New task for today…", comment: "Placeholder of the quick-add field, which a keyboard shortcut opens from any app. The task goes to My Day.")) {
                    Text("New task for today…", comment: "Placeholder of the quick-add field, which a keyboard shortcut opens from any app. The task goes to My Day.")
                }
                .textFieldStyle(.plain)
                .focused($isFocused)
            }
            .font(.title)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            HStack {
                // Key symbols are not translated: `verbatim` keeps them out
                // of the string catalog. "esc" is the word on the key itself.
                KeyHint(key: "↩") {
                    Text("Add to My Day", comment: "Hint under the quick-add field: what the Return key does.")
                }
                Spacer()
                KeyHint(key: "esc") {
                    Text("Cancel", comment: "Hint under the quick-add field: what the Esc key does.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .frame(width: Self.width)
        // Liquid Glass, the material of macOS 26 and later, as Spotlight's
        // field has: it blurs what lies behind the window.
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        // Set once the panel has the keyboard. Focus asked for earlier, or
        // in a new view at each opening, held only the first time: from the
        // second opening on, the window itself kept the keyboard (step 5.2).
        .onChange(of: model.focusRequests) {
            isFocused = true
        }
    }
}

/// A key and what it does, such as "↩ Add to My Day"; read by VoiceOver as one
/// element.
private struct KeyHint<Label: View>: View {
    let key: String
    @ViewBuilder let label: Label

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: key)
                .fontWeight(.semibold)
            label
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    QuickAddView(model: QuickAddModel())
        .padding()
}
