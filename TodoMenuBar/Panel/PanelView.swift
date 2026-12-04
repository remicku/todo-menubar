import SwiftUI
import TodoCore

/// The panel that opens from the menu-bar icon (PLAN.md §3.1).
///
/// The header (My Day, how many tasks remain, today's date), today's tasks,
/// and the bottom bar ("Open To Do", the sync indicator, the gear). Read-only
/// until M4: the checkboxes do nothing yet, and the add field is not there.
/// Signed out, the list area says how to sign in instead.
struct PanelView: View {
    /// Opens a window of one of the app's scenes by its identifier.
    @Environment(\.openWindow) private var openWindow

    /// `nil` when the app has no client ID (`AppEnvironment`), like `store`.
    @Environment(AccountStore.self) private var account: AccountStore?
    /// Today's tasks and the sync state. `@Observable`: the panel redraws
    /// when the snapshot, the day or the status changes.
    @Environment(TodayStore.self) private var store: TodayStore?

    /// The "Completed" section starts collapsed (§3.1), then stays as left.
    @State private var showsCompleted = false
    /// The height of the rows, measured, so that the list area is exactly
    /// as tall as they are, up to `maxListHeight`.
    @State private var rowsHeight: CGFloat = 0

    private let dayText = DayText(locale: AppConfig.interfaceLocale, calendar: .current)

    /// With the header and the bottom bar, the panel grows to about 480 pt,
    /// then the list scrolls (§3).
    private static let maxListHeight: CGFloat = 380
    /// The height of the list area when it holds a sentence instead of tasks.
    private static let messageHeight: CGFloat = 160

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity)
            Divider()
            bottomBar
        }
        .frame(width: 340)
    }

    /// The store, when someone is signed in: the only time it has tasks.
    private var signedInStore: TodayStore? {
        account?.isSignedIn == true ? store : nil
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                // `comment:` is shown to translators next to the string in the
                // catalog (`Localizable.xcstrings`). The same text is used for
                // the menu-bar icon's VoiceOver label, with the same comment.
                Text("My Day", comment: "The name of Microsoft To Do's My Day view, as the To Do apps write it in this language.")
                    .font(.title2.bold())
                Spacer()
                if let store = signedInStore, store.snapshot != nil {
                    // An `Int` in the text gives the key "%lld remaining",
                    // whose plural forms are in the string catalog.
                    Text("\(store.remainingCount) remaining", comment: "Panel header: how many of today's tasks are not completed yet.")
                        .foregroundStyle(.secondary)
                        // It counts the tasks shown, greyed with them when
                        // they are of an earlier day.
                        .opacity(store.isStale ? 0.5 : 1)
                }
            }
            // The day of the store, which the sync engine moves on at
            // midnight even while the panel stays open (§4.5). Signed out,
            // nothing moves it: the clock's day.
            Text(dayText.header(for: signedInStore?.today ?? LocalDay(date: .now, calendar: .current)))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: List area

    /// The tasks once signed in, otherwise what to do first (§3.1, "Signed
    /// out").
    @ViewBuilder
    private var content: some View {
        switch account?.state {
        case .signedIn:
            if let store {
                tasks(of: store)
            }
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
            .frame(height: Self.messageHeight)
        case nil:
            NotConfiguredText()
                .padding(.horizontal, 24)
                .frame(height: Self.messageHeight)
        }
    }

    @ViewBuilder
    private func tasks(of store: TodayStore) -> some View {
        if let snapshot = store.snapshot {
            Group {
                if snapshot.tasks.isEmpty {
                    EmptyMyDay()
                        .frame(height: Self.messageHeight)
                } else {
                    scrollingRows(of: store, snapshot: snapshot)
                }
            }
            // A snapshot of an earlier day (the cache at launch, or the
            // tasks shown at midnight) is greyed until a refresh brings
            // today's (§4.5).
            .opacity(store.isStale ? 0.5 : 1)
        } else {
            // No task known yet: the first refresh after a sign-in, or a
            // launch with no cache. The indicator below says why it lasts.
            // An empty area, not an empty `Group`, which would take its
            // frame away with it.
            Color.clear
                .frame(height: Self.messageHeight)
                .overlay {
                    if store.status == .syncing || store.status == .idle {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
        }
    }

    /// The open tasks in My Day's order, then "Completed". As tall as the
    /// rows, up to `maxListHeight`; beyond, it scrolls.
    private func scrollingRows(of store: TodayStore, snapshot: TodaySnapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if store.openTasks.isEmpty {
                    AllDone()
                }
                ForEach(store.openTasks) { task in
                    TaskRow(task: task, list: snapshot.list(of: task), today: store.today)
                }
                let completed = store.completedTasks
                if !completed.isEmpty {
                    CompletedSection(
                        tasks: completed,
                        list: snapshot.list(of:),
                        today: store.today,
                        isExpanded: $showsCompleted
                    )
                    .padding(.top, store.openTasks.isEmpty ? 0 : 6)
                }
            }
            .padding(.vertical, 6)
            // A scroll view takes the height it is offered, whatever its
            // content: the rows report theirs, and the frame below uses it.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                rowsHeight = height
            }
        }
        .frame(height: min(rowsHeight, Self.maxListHeight))
        // No rubber-band bounce while every row fits.
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        // No spacing of the stack's own: it would also apply on both sides of
        // each spacer. The indicator needs the room: in French its longest
        // texts are about 175 pt wide ("Erreur · nouvel essai maintenant").
        HStack(spacing: 0) {
            Button {
                ToDoAppLauncher.open()
            } label: {
                // The long form of `Button("Open To Do", systemImage: …)`,
                // because only `Text` takes a comment for translators.
                Label {
                    Text("Open To Do", comment: "Button that opens the Microsoft To Do app. \"To Do\" is the app's name: keep it as is.")
                } icon: {
                    Image(systemName: "arrow.up.forward.app")
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            if let store = signedInStore {
                SyncIndicator(status: store.status)
            }
            Spacer(minLength: 8)
            Button("Settings", systemImage: "gearshape") {
                SettingsWindowBehavior.open(with: openWindow)
            }
            // The gear alone, as in the mockup; the title stays for VoiceOver
            // and appears as a tooltip.
            .labelStyle(.iconOnly)
            .help("Settings")
            .layoutPriority(1)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

#Preview {
    PanelView()
}
