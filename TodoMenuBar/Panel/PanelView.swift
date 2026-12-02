import SwiftUI
import TodoCore

/// The panel that opens from the menu-bar icon (PLAN.md §3.1).
///
/// Steps 1.3 and 1.4 build its frame: the header with today's date, the area
/// where the tasks will go, and the bottom bar, where the gear opens the
/// settings window and "Open To Do" does nothing yet. Step 2.4 fills the area
/// when nobody is signed in. The tasks, the "remaining" count, the add field
/// and the sync indicator come with M3 and M4.
struct PanelView: View {
    /// Dates are written in the UI language, which macOS picked among the app's
    /// translations, and which can differ from the system language: on a German
    /// Mac the UI falls back to English, and the date must too (PLAN.md §4.8).
    private let dayText = DayText(
        locale: Bundle.main.preferredLocalizations.first.map {
            Locale(interfaceLanguage: $0, regionalSettings: .current)
        } ?? .current,
        calendar: .current
    )

    /// Opens a window of one of the app's scenes by its identifier.
    @Environment(\.openWindow) private var openWindow

    /// `nil` when the app has no client ID (`AppEnvironment`).
    @Environment(AccountStore.self) private var account: AccountStore?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity)
                .frame(height: 160)
            Divider()
            bottomBar
        }
        .frame(width: 340)
    }

    /// The list area: the tasks once signed in, otherwise what to do first
    /// (PLAN.md §3.1, "Signed out").
    @ViewBuilder
    private var content: some View {
        switch account?.state {
        case .signedIn:
            // The task list goes here (step 3.7).
            Color.clear
        case .signedOut, .signingIn:
            VStack(spacing: 12) {
                Text("Sign in with your personal Microsoft account.")
                    .multilineTextAlignment(.center)
                // Signing in happens in the settings window, where the sign-in
                // sheet has a window to open over.
                Button("Sign In…") {
                    SettingsWindowBehavior.open(with: openWindow)
                }
            }
            .padding(.horizontal, 24)
        case nil:
            NotConfiguredText()
                .padding(.horizontal, 24)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            // `comment:` is shown to translators next to the string in the
            // catalog (`Localizable.xcstrings`). The same text is used for the
            // menu-bar icon's VoiceOver label, with the same comment.
            Text("My Day", comment: "The name of Microsoft To Do's My Day view, as the To Do apps write it in this language.")
                .font(.title2.bold())
            // The day is read again each time SwiftUI draws the panel. Following
            // midnight while the panel stays open comes with the sync engine
            // (step 3.6), which watches for the day change.
            Text(dayText.header(for: LocalDay(date: .now, calendar: .current)))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var bottomBar: some View {
        HStack {
            Button {
                // Opens the To Do app from step 3.7.
            } label: {
                // The long form of `Button("Open To Do", systemImage: …)`,
                // because only `Text` takes a comment for translators.
                Label {
                    Text("Open To Do", comment: "Button that opens the Microsoft To Do app. \"To Do\" is the app's name: keep it as is.")
                } icon: {
                    Image(systemName: "arrow.up.forward.app")
                }
            }
            Spacer()
            Button("Settings", systemImage: "gearshape") {
                SettingsWindowBehavior.open(with: openWindow)
            }
            // The gear alone, as in the mockup; the title stays for VoiceOver
            // and appears as a tooltip.
            .labelStyle(.iconOnly)
            .help("Settings")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

#Preview {
    PanelView()
}
