import SwiftUI
import TodoCore

/// The app: an icon in the menu bar that opens the panel (design.md §3.1), and a
/// settings window (§3.3).
///
/// There is no Dock icon and no main window: the app is an agent
/// (`LSUIElement`), out of the Dock and ⌘Tab except while the settings window
/// is open (`SettingsWindowBehavior`).
@main
struct TodoMenuBarApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(environment.account)
                .environment(environment.today)
                // The title depends on the chosen source, before any task
                // is known.
                .environment(environment.preferences)
                // The panel's content appears at each opening and disappears
                // at each closing (M18): the engine refreshes at once, and
                // polls every 15 s instead of 60 while it is open (§4.5).
                .onAppear { environment.setPanelVisible(true) }
                .onDisappear { environment.setPanelVisible(false) }
        } label: {
            // The icon, and the count when the settings ask for it.
            MenuBarLabel(account: environment.account, today: environment.today, preferences: environment.preferences)
        }
        // `.window` shows the content in a panel instead of a menu. On macOS 27
        // AppKit runs that panel as an "expanded interface session" and handles
        // its focus and its closing (design.md M5, decision 7).
        .menuBarExtraStyle(.window)

        // A plain window, opened from the panel's gear (design.md decision 9).
        Window("Settings", id: SettingsWindowBehavior.windowID) {
            SettingsWindowContent {
                SettingsView()
                    .environment(environment.preferences)
                    .environment(environment.account)
                    .environment(environment.accessCheck)
                    // "Sign-in required" shows in the account section too.
                    .environment(environment.today)
            }
            // Runs when the window closes (M16).
            .onDisappear(perform: SettingsWindowBehavior.didClose)
        }
        // SwiftUI would show the window at launch: the app shows only its icon.
        .defaultLaunchBehavior(.suppressed)
        // Nor does it reopen the window at launch because it was open at quit.
        .restorationBehavior(.disabled)
        // The window's size is the view's size, so it cannot be resized.
        .windowResizability(.contentSize)
    }
}

/// What the menu bar shows (design.md §3.4): the icon, followed by the number
/// of tasks remaining when "Show the remaining count in the menu bar" is on
/// (§3.3). The number is the panel header's ("3 remaining"), and shows when
/// the header does: signed in, once some tasks are known.
///
/// A view of its own: SwiftUI redraws it when what its `body` reads of the
/// `@Observable` objects changes, the count included, even while the panel
/// is closed.
private struct MenuBarLabel: View {
    let account: AccountStore?
    let today: TodayStore?
    let preferences: Preferences

    var body: some View {
        HStack(spacing: 3) {
            // A template image: macOS tints it for light, dark and
            // highlighted bars (§3.4).
            Image(.menuBarIcon)
                // Without a label, VoiceOver reads the asset's name,
                // "MenuBarIcon" (M15). Same text and comment as the panel's
                // title, so that the catalog has one entry for both.
                .accessibilityLabel(Text("My Day", comment: "The name of Microsoft To Do's My Day view, as the To Do apps write it in this language."))
            if let remaining {
                // A number, formatted for the locale: not a string of the
                // catalog. Digits of one width, so that the icon does not
                // move when the number changes.
                Text(remaining, format: .number)
                    .monospacedDigit()
            }
        }
    }

    /// The header's "remaining" number, or `nil` when there is nothing to
    /// show: the setting is off, nobody is signed in, or no task is known
    /// yet.
    private var remaining: Int? {
        guard preferences.showsCountInMenuBar, account?.isSignedIn == true,
              let today, today.snapshot != nil
        else { return nil }
        return today.remainingCount
    }
}
