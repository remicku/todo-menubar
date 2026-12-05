import SwiftUI
import TodoCore

/// The panel that opens from the menu-bar icon (PLAN.md §3.1).
///
/// The header (My Day, how many tasks remain, today's date), today's tasks,
/// the field that adds a task, and the bottom bar ("Open To Do", the sync
/// indicator, the gear). A click on a checkbox ticks or unticks the task.
/// Above the tasks, a notice while changes older than 24 hours were given up.
/// Signed out, the list area says how to sign in instead, and there is no
/// add field.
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
    /// The tasks ticked in the last 1.5 s, by ID: they stay struck through
    /// where they were before moving to "Completed" (§3.1). Each with the
    /// tick it stays for, so that a tick, untick and tick again stays its
    /// full time.
    @State private var lingering: [String: UUID] = [:]

    /// How long a ticked task stays among the open ones (§3.1).
    private static let lingerTime: Duration = .milliseconds(1500)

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
            if let store = signedInStore, store.hasExpiredChanges {
                ExpiredChangesNotice()
                Divider()
            }
            content
                .frame(maxWidth: .infinity)
            Divider()
            if let store = signedInStore {
                AddTaskField { title in
                    store.add(title: title)
                }
                Divider()
            }
            bottomBar
        }
        .frame(width: 340)
        // The panel's content disappears each time the panel closes (PLAN.md
        // M18): a notice of changes given up has been seen by then.
        .onDisappear {
            store?.acknowledgeExpiredChanges()
        }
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
        let isEmpty = store.openTasks.isEmpty && store.completedTasks.isEmpty
        // A task added before the first snapshot shows all the same.
        if store.snapshot != nil || !isEmpty {
            Group {
                if isEmpty {
                    EmptyMyDay()
                        .frame(height: Self.messageHeight)
                } else {
                    scrollingRows(of: store)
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
    private func scrollingRows(of store: TodayStore) -> some View {
        let kept = Set(lingering.keys)
        let open = store.openTasks(keeping: kept)
        let completed = store.completedTasks(keeping: kept)
        // The list of a task, when the snapshot knows it.
        let list = { (task: TodoTask) in store.snapshot?.list(of: task) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if open.isEmpty {
                    AllDone()
                }
                ForEach(open) { task in
                    TaskRow(
                        task: task,
                        list: list(task),
                        today: store.today,
                        failure: store.failure(of: task),
                        canToggle: store.canChangeCompletion(of: task)
                    ) {
                        store.retry(task)
                    } toggle: {
                        setCompleted(!task.isCompleted, task, in: store)
                    }
                }
                if !completed.isEmpty {
                    CompletedSection(
                        tasks: completed,
                        list: list,
                        today: store.today,
                        isExpanded: $showsCompleted,
                        failure: store.failure(of:),
                        retry: store.retry
                    ) { task in
                        setCompleted(false, task, in: store)
                    }
                    .padding(.top, open.isEmpty ? 0 : 6)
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

    /// Ticks or unticks `task`: struck through at once, sent by the sync
    /// engine. A ticked task stays in its place for 1.5 s before it moves
    /// to "Completed" (§3.1); an unticked one goes back among the open
    /// tasks at once.
    private func setCompleted(_ isCompleted: Bool, _ task: TodoTask, in store: TodayStore) {
        store.setCompleted(isCompleted, for: task)
        guard isCompleted else {
            lingering[task.id] = nil
            return
        }
        let tick = UUID()
        lingering[task.id] = tick
        // On the main actor, like the view. A task, not a timer on the
        // panel: each tick has its own end.
        Task {
            try? await Task.sleep(for: Self.lingerTime)
            guard lingering[task.id] == tick else { return }
            withAnimation {
                lingering[task.id] = nil
            }
        }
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
                SyncIndicator(status: store.status) {
                    // "Sign-in required": the sign-in happens in the settings.
                    SettingsWindowBehavior.open(with: openWindow)
                }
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
