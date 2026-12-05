import Observation
import SwiftUI
import TodoCore

/// What the quick-add popup shows, kept by `QuickAddController` for the life
/// of the app: the popup has one view, made once, and the controller resets
/// it each time the popup closes.
@Observable
final class QuickAddModel {
    /// What takes the field's place (§3.2).
    enum Content: Equatable {
        /// Someone is signed in: the field.
        case field
        /// Return added the task: "Added", until the popup closes.
        case added
        /// No one is signed in, or a sign-in is under way: "Sign in from
        /// Settings".
        case signInNeeded
        /// The app was built without a client ID: it can never sign in.
        case notConfigured
    }

    /// The text of the field.
    var title = ""
    /// Goes up by one each time the popup takes the keyboard: the view then
    /// puts the cursor in the field. A count rather than a flag, so that
    /// each request is a change the view sees.
    var focusRequests = 0
    /// Return added the task.
    var hasAdded = false

    /// Who is signed in; `nil` without a client ID. `@Observable` too: the
    /// popup follows a sign-in or a sign-out without being reopened.
    private let account: AccountStore?

    init(account: AccountStore?) {
        self.account = account
    }

    /// What the popup shows now. The panel shows its add field in the same
    /// states (`PanelView`): only while signed in.
    var content: Content {
        guard let account else { return .notConfigured }
        guard account.isSignedIn else { return .signInNeeded }
        return hasAdded ? .added : .field
    }
}

/// The content of the quick-add popup (PLAN.md §3.2): a large field, and
/// under it what Return and Esc do.
///
/// Return adds the task to My Day (`submit`, from `QuickAddController`); the
/// field's place then says "Added" until the popup closes. Signed out, it
/// says "Sign in from Settings" instead of showing the field.
struct QuickAddView: View {
    /// `@Bindable` gives the field a binding to the model's `title`.
    @Bindable var model: QuickAddModel
    /// Return in the field: adds a task titled with the text. `false` when
    /// there was nothing to add, and the field stays as it is.
    let submit: () -> Bool
    /// Whether the field has the keyboard.
    @FocusState private var isFocused: Bool

    /// About the width of Spotlight's field (§3.2).
    static let width: CGFloat = 560

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(checkmarkStyle)
                    // A short bounce when the task is added: the "✓" of
                    // "Added ✓" (§3.2).
                    .symbolEffect(.bounce, value: model.hasAdded)
                    .accessibilityHidden(true)
                // The field stays in place, hidden, when a message takes its
                // place: the row keeps its height, so the window keeps its
                // size, and the field keeps the keyboard it was given (step
                // 5.2). Signed out it is disabled: nothing can be typed into
                // it then.
                ZStack(alignment: .leading) {
                    field
                        .opacity(model.content == .field ? 1 : 0)
                        .disabled(model.content == .signInNeeded || model.content == .notConfigured)
                        .accessibilityHidden(model.content != .field)
                    message
                        // One line, so that the window keeps its size; a
                        // long translation shrinks instead of wrapping.
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .font(.title)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            HStack {
                // Key symbols are not translated: `verbatim` keeps them out
                // of the string catalog. "esc" is the word on the key itself.
                // Signed out, Return has nothing to add.
                if model.content == .field || model.content == .added {
                    KeyHint(key: "↩") {
                        Text("Add to My Day", comment: "Hint under the quick-add field: what the Return key does.")
                    }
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

    private var field: some View {
        // `prompt` is the grey text shown while the field is empty; the
        // label is what VoiceOver reads (PLAN.md P18).
        TextField(text: $model.title, prompt: Text("New task for today…", comment: "Placeholder of the quick-add field, which a keyboard shortcut opens from any app. The task goes to My Day.")) {
            Text("New task for today…", comment: "Placeholder of the quick-add field, which a keyboard shortcut opens from any app. The task goes to My Day.")
        }
        .textFieldStyle(.plain)
        .focused($isFocused)
        .onSubmit {
            // Nothing to add (a blank title): the cursor stays for typing.
            if !submit() {
                isFocused = true
            }
        }
    }

    /// What shows in the field's place when it is hidden.
    @ViewBuilder
    private var message: some View {
        switch model.content {
        case .field:
            EmptyView()
        case .added:
            Text("Added", comment: "Shown for a moment in the quick-add popup, in place of the field, once Return has added the task to My Day.")
        case .signInNeeded:
            Text("Sign in from Settings", comment: "Shown in the quick-add popup, in place of the field, while no one is signed in. Settings is the app's settings window, opened from the gear of the menu-bar panel.")
                .foregroundStyle(.secondary)
        case .notConfigured:
            NotConfiguredText()
        }
    }

    /// The check mark before the field: the accent colour, green once the
    /// task is added, grey while there is nothing to type.
    private var checkmarkStyle: AnyShapeStyle {
        switch model.content {
        case .field: AnyShapeStyle(.tint)
        case .added: AnyShapeStyle(.green)
        case .signInNeeded, .notConfigured: AnyShapeStyle(.secondary)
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

#Preview("Not configured") {
    QuickAddView(model: QuickAddModel(account: nil)) { true }
        .padding()
}
