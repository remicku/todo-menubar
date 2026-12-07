import AppKit
import KeyboardShortcuts
import SwiftUI
import TodoCore

/// The settings window's content (PLAN.md §3.3): one pane, no tabs.
///
/// Step 1.4 laid it out with inert controls; each came to life in its own
/// step: the account in 2.4, the shortcut in 5.1, the source of today's
/// tasks in 6.2, the other display settings, Refresh and the last sync in
/// 6.3. "Open at login" is still bound to a constant (`.constant(false)`),
/// so a click leaves it as it is, until step 6.4.
struct SettingsView: View {
    /// What the controls change, saved for the next launch. `nil` only in
    /// a preview.
    @Environment(Preferences.self) private var preferences: Preferences?
    /// `nil` when the app has no client ID (`AppEnvironment`).
    @Environment(AccountStore.self) private var account: AccountStore?
    /// Reads the account's lists when the account row appears: the list
    /// picker offers them.
    @Environment(AccessCheck.self) private var accessCheck: AccessCheck?
    /// Says whether Microsoft asks for the sign-in again, when the tasks
    /// were last read, and takes Refresh.
    @Environment(TodayStore.self) private var today: TodayStore?

    private let timeText = TimeText(locale: AppConfig.interfaceLocale, calendar: .current)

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
                if let preferences {
                    // The lists of the account signed in only.
                    DisplayRows(preferences: preferences, lists: isSignedIn ? accessCheck?.lists : nil)
                }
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
                    // The sync engine reads at once (`AppEnvironment`), and
                    // the time beside it says "now" when it is done.
                    Button("Refresh") {
                        today?.refresh()
                    }
                    .disabled(!isSignedIn)
                } label: {
                    // Redrawn every second, so that "12 sec. ago" counts,
                    // as in the panel's indicator.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("Last sync: \(lastSync(now: context.date))", comment: "%@ is how long ago the app last synced with Microsoft To Do, for instance \"12 sec. ago\".")
                    }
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

    private var isSignedIn: Bool {
        account?.isSignedIn == true
    }

    /// How long ago the tasks on screen were read from Microsoft (§3.3),
    /// "12 sec. ago" or "now", in the abbreviated style of the panel's
    /// indicator (P7). It is the time of the snapshot the panel shows, so
    /// at launch, before the first refresh, that of the snapshot the last
    /// session saved. A dash while signed out, or before any read.
    private func lastSync(now: Date) -> String {
        guard isSignedIn, let fetchedAt = today?.snapshot?.fetchedAt else { return Self.noValue }
        return timeText.relative(fetchedAt, now: now)
    }

    /// Stands for a value that does not exist yet. Not a word, so not translated.
    private static let noValue = "—"
}

#Preview {
    // The preview's own settings, not the app's.
    SettingsView()
        .environment(Preferences(defaults: UserDefaults(suiteName: "SettingsPreview") ?? .standard))
}
