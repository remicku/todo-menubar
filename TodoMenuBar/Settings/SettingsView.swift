import AppKit
import KeyboardShortcuts
import SwiftUI
import TodoCore

/// The settings window's content (PLAN.md §3.3): one pane, no tabs.
///
/// Step 1.4 lays it out with inert controls: the buttons do nothing and the
/// checkboxes and pickers are bound to constants (`.constant(…)`), so a click
/// leaves them as they are. Each control comes to life in its own step: the
/// account in 2.4, the source picker in 6.2, the shortcut in 5.1, launch at
/// login in 6.4, the rest in 6.3. The account, the source of today's tasks,
/// the shortcut and Quit work already.
struct SettingsView: View {
    /// What the controls change, saved for the next launch. `nil` only in
    /// a preview.
    @Environment(Preferences.self) private var preferences: Preferences?
    /// `nil` when the app has no client ID (`AppEnvironment`).
    @Environment(AccountStore.self) private var account: AccountStore?
    @Environment(AccessCheck.self) private var accessCheck: AccessCheck?
    /// Says whether Microsoft asks for the sign-in again.
    @Environment(TodayStore.self) private var today: TodayStore?

    var body: some View {
        Form {
            Section("Account") {
                if let account {
                    AccountRows(account: account, check: accessCheck, today: today)
                } else {
                    NotConfiguredText()
                }
            }

            Section {
                // The sync engine reads the other source at once
                // (`AppEnvironment`); the panel's title follows the tasks.
                Picker("Today's tasks", selection: todaySource) {
                    Text("My Day (To Do)", comment: "Where today's tasks come from: Microsoft To Do's My Day view.")
                        .tag(TodaySource.myDay)
                    Text("Due today and overdue", comment: "Where today's tasks come from: the tasks whose due date is today or earlier.")
                        .tag(TodaySource.dueDate)
                }
                .pickerStyle(.radioGroup)

                // Step 6.3 fills it with the lists; "Tasks" is the app's own
                // name for the default list (decision 32).
                Picker("New tasks go to", selection: .constant(defaultListTag)) {
                    Text("Tasks", comment: "The name of Microsoft To Do's built-in default list, as the To Do apps write it in this language.")
                        .tag(defaultListTag)
                }

                Toggle("Include tasks due today", isOn: .constant(true))
                Toggle("Show completed tasks", isOn: .constant(true))
                Toggle("Show the remaining count in the menu bar", isOn: .constant(false))
            } header: {
                // The long form of `Section("Display")`, because only `Text`
                // takes a comment for translators.
                Text("Display", comment: "Settings section title: what the panel shows.")
            }

            Section("Shortcut") {
                LabeledContent {
                    // Shows the shortcut (⌃⌥T until changed); a click records
                    // a new one, ✕ clears it. The library saves it and moves
                    // the hot key itself. Its own few words ("Record
                    // Shortcut"…) come translated from its bundle, not from
                    // our catalog.
                    KeyboardShortcuts.Recorder(for: .quickAdd)
                } label: {
                    Text("Quick add", comment: "Label of the keyboard shortcut that opens the quick-add field from any app.")
                }
            }

            Section("General") {
                Toggle("Open at login", isOn: .constant(false))

                LabeledContent {
                    Button("Refresh") {}
                } label: {
                    // Step 6.3 puts the time since the last sync in place of the dash.
                    Text("Last sync: \(Self.noValue)", comment: "%@ is how long ago the app last synced with Microsoft To Do, for instance \"12 sec. ago\".")
                }

                // The name comes from the bundle, never from a literal
                // (decision 22). The key in the string catalog is "Quit %@".
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit \(AppConfig.displayName)", comment: "%@ is the app's name.")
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

    /// "Today's tasks" (PLAN.md §4.4): My Day, or the tasks due today and
    /// overdue. Without preferences (a preview), My Day, and a click changes
    /// nothing.
    private var todaySource: Binding<TodaySource> {
        Binding {
            preferences?.todaySource ?? .myDay
        } set: { source in
            preferences?.todaySource = source
        }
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
