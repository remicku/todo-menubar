import AppKit
import SwiftUI

/// The settings window's content (PLAN.md §3.3): one pane, no tabs.
///
/// Step 1.4 lays it out with inert controls: the buttons do nothing and the
/// checkboxes and pickers are bound to constants (`.constant(…)`), so a click
/// leaves them as they are. Each control comes to life in its own step: the
/// account in 2.4, the source picker in 6.2, the shortcut in 5.1, launch at
/// login in 6.4, the rest in 6.3. Only Quit works already.
struct SettingsView: View {
    var body: some View {
        Form {
            Section("Account") {
                // The signed-out state, which is the only one until step 2.4.
                // Signed in, this row shows the account's address and Sign Out.
                LabeledContent("Microsoft account") {
                    Button("Sign In…") {}
                }
            }

            Section("Display") {
                Picker("Today's tasks", selection: .constant(TodaySource.myDay)) {
                    Text("My Day (To Do)").tag(TodaySource.myDay)
                    Text("Due today and overdue").tag(TodaySource.dueDate)
                }
                .pickerStyle(.radioGroup)

                // Step 6.3 fills it with the lists; "Tasks" is the app's own
                // name for the default list (decision 32).
                Picker("New tasks go to", selection: .constant(defaultListTag)) {
                    Text("Tasks").tag(defaultListTag)
                }

                Toggle("Include tasks due today", isOn: .constant(true))
                Toggle("Show completed tasks", isOn: .constant(true))
                Toggle("Show the remaining count in the menu bar", isOn: .constant(false))
            }

            Section("Shortcut") {
                LabeledContent("Quick add") {
                    // The default shortcut (§0), shown as text until step 5.1
                    // puts the recorder here. Key symbols are not translated:
                    // `verbatim` keeps them out of the string catalog.
                    Text(verbatim: "⌃⌥T")
                }
            }

            Section("General") {
                Toggle("Open at login", isOn: .constant(false))

                LabeledContent {
                    Button("Refresh") {}
                } label: {
                    // Step 6.3 puts the time since the last sync in place of the dash.
                    Text("Last sync: \(Self.noValue)")
                }

                // The name comes from the bundle, never from a literal
                // (decision 22). The key in the string catalog is "Quit %@".
                Button("Quit \(AppConfig.displayName)") {
                    NSApp.terminate(nil)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // The window takes the form's height (`.windowResizability(.contentSize)`
        // on the scene): the form never needs to scroll.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The two sources of "today" (PLAN.md §4.4). A placeholder until the
    /// preference exists in step 6.2.
    private enum TodaySource: Hashable {
        case myDay, dueDate
    }

    /// The `wellknownListName` of the default list (PLAN.md G5), used as the
    /// placeholder selection of "New tasks go to".
    private let defaultListTag = "defaultList"

    /// Stands for a value that does not exist yet. Not a word, so not translated.
    private static let noValue = "—"
}

#Preview {
    SettingsView()
}
