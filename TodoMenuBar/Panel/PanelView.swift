import AppKit
import SwiftUI
import TodoCore
import os

/// The panel that opens from the menu-bar icon (PLAN.md §3.1).
///
/// The header (My Day, how many tasks remain, today's date), today's tasks,
/// the field that adds a task, and the bottom bar ("Open To Do", the sync
/// indicator, the gear). A click on a checkbox ticks or unticks the task.
/// Above the tasks, a notice while changes older than 24 hours were given up.
/// Signed out, the list area says how to sign in instead, and there is no
/// add field.
///
/// While it lists the tasks due today and overdue instead of My Day (§4.4,
/// step 6.2), its title is "Today"; when that is because My Day could not be
/// read, a banner above the tasks says so.
///
/// With "Show completed tasks" off in the settings (§3.3, step 6.3), there
/// is no "Completed" section: a ticked task leaves the list after its 1.5 s.
///
/// The keyboard (§3.1, step 6.1): the panel opens with the keyboard on the
/// list and nothing selected, so nothing is highlighted until an arrow key
/// is pressed; ↑ and ↓ move the selection, Space ticks or unticks the task,
/// or opens or closes "Completed" from its title, Return opens the To Do
/// app on a search for the task's title (step 6.5), Tab goes to the add
/// field and back, and Esc closes the panel.
struct PanelView: View {
    /// Opens a window of one of the app's scenes by its identifier.
    @Environment(\.openWindow) private var openWindow

    /// `nil` when the app has no client ID (`AppEnvironment`), like `store`.
    @Environment(AccountStore.self) private var account: AccountStore?
    /// Today's tasks and the sync state. `@Observable`: the panel redraws
    /// when the snapshot, the day or the status changes.
    @Environment(TodayStore.self) private var store: TodayStore?
    /// The settings: the source chosen, for the title before any task is
    /// known, and whether to show the completed tasks. `nil` only in a
    /// preview.
    @Environment(Preferences.self) private var preferences: Preferences?

    /// The "Completed" section starts collapsed (§3.1), then stays as left.
    @State private var showsCompleted = false
    /// The row the keyboard is on. Drawn only while the list has the
    /// keyboard; none at each opening, until an arrow key picks one.
    @State private var selection: PanelRow?
    /// Whether the list of tasks has the keyboard, rather than the add
    /// field: ↑, ↓ and Space act on `selection` then. Tab and Shift-Tab go
    /// from one to the other with no code here: by default, macOS stops Tab
    /// at text fields and at views that take the keyboard, such as this
    /// list, and not at buttons.
    @FocusState private var listHasKeyboard: Bool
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

    /// Debug lines only, read with `log stream --level debug`: the panel
    /// cannot be opened from a script (M6), so the log is how to see where
    /// the keyboard went.
    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "Panel")

    /// With the header and the bottom bar, the panel grows to about 480 pt,
    /// then the list scrolls (§3).
    private static let maxListHeight: CGFloat = 380
    /// The height of the list area when it holds a sentence instead of tasks.
    private static let messageHeight: CGFloat = 160

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // The tasks on screen stand in for My Day, which failed (§3.1).
            if signedInStore?.snapshot?.source == .dueDateFallback {
                MyDayUnavailableBanner()
                Divider()
            }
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
        // The panel's content appears each time the panel opens (PLAN.md
        // M18). The keyboard starts on the list with nothing selected
        // (§3.1): the panel is mostly used with the mouse, so a highlight
        // shows only once the arrow keys are used. With no task, the
        // keyboard stays where AppKit puts it, in the add field (M15).
        .onAppear {
            selection = nil
            if let store = signedInStore, !rows(of: store).isEmpty {
                listHasKeyboard = true
            }
        }
        // It disappears each time the panel closes: a notice of changes
        // given up has been seen by then.
        .onDisappear {
            store?.acknowledgeExpiredChanges()
        }
    }

    /// The store, when someone is signed in: the only time it has tasks.
    private var signedInStore: TodayStore? {
        account?.isSignedIn == true ? store : nil
    }

    /// Whether the settings let the panel show the completed tasks. The
    /// count in the header counts the open ones either way.
    private var listsCompletedTasks: Bool {
        preferences?.showsCompletedTasks ?? true
    }

    /// Whether the panel shows My Day, rather than the tasks due today and
    /// overdue: as the tasks on screen say, or, before any, as the settings
    /// choose.
    private var showsMyDay: Bool {
        if let snapshot = signedInStore?.snapshot {
            return snapshot.source.isMyDay
        }
        return preferences?.todaySource != .dueDate
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                title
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

    /// "My Day", or "Today" while the panel lists tasks by due date (§3.5).
    @ViewBuilder
    private var title: some View {
        if showsMyDay {
            // `comment:` is shown to translators next to the string in the
            // catalog (`Localizable.xcstrings`). The same text is used for
            // the menu-bar icon's VoiceOver label, with the same comment.
            Text("My Day", comment: "The name of Microsoft To Do's My Day view, as the To Do apps write it in this language.")
        } else {
            Text("Today", comment: "Panel title while it lists the tasks due today and overdue, from their due dates, instead of Microsoft To Do's My Day.")
        }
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
                    EmptyMyDay(listsByDueDate: !showsMyDay)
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
    ///
    /// The list takes the keyboard as a whole, and draws its selected row
    /// itself: `List(selection:)` would do both, but it has no height of
    /// its own (0 pt measured in step 6.1) and the panel is as tall as its
    /// rows (step 3.7).
    private func scrollingRows(of store: TodayStore) -> some View {
        let kept = Set(lingering.keys)
        let open = store.openTasks(keeping: kept)
        let completed = listsCompletedTasks ? store.completedTasks(keeping: kept) : []
        let rows = Self.rows(open: open, completed: completed, showsCompleted: showsCompleted)
        // The selected row is drawn only while the list has the keyboard:
        // in the add field, the keyboard is no longer on it.
        let highlighted = listHasKeyboard ? selection : nil
        // The list of a task, when the snapshot knows it.
        let list = { (task: TodoTask) in store.snapshot?.list(of: task) }
        // Scrolls to a row by its `id`, for the selection.
        return ScrollViewReader { scroller in
            ScrollView {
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
                            canToggle: store.canChangeCompletion(of: task),
                            isSelected: highlighted == .open(task.id),
                            openInToDo: { openInToDo(task) }
                        ) {
                            store.retry(task)
                        } toggle: {
                            setCompleted(!task.isCompleted, task, in: store)
                        }
                        .id(PanelRow.open(task.id))
                    }
                    if !completed.isEmpty {
                        CompletedSection(
                            tasks: completed,
                            list: list,
                            today: store.today,
                            isExpanded: $showsCompleted,
                            highlighted: highlighted,
                            failure: store.failure(of:),
                            retry: store.retry,
                            openInToDo: openInToDo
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
            // A stop for Tab, and the view that gets the keys below.
            .focusable()
            .focused($listHasKeyboard)
            // No focus ring around the whole list: the selected row shows
            // where the keyboard is.
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard Self.isPlain(press) else { return .ignored }
                selection = RowSelection.move(press.key == .upArrow ? .up : .down, from: selection, in: rows)
                return .handled
            }
            // Down only: holding Space must not tick and untick in turn.
            // With nothing selected, Space does nothing, without a beep.
            .onKeyPress(.space, phases: .down) { press in
                guard Self.isPlain(press) else { return .ignored }
                activate(selection, open: open, completed: completed, in: store)
                return .handled
            }
            // Return searches for the selected task in the To Do app, as a
            // click on its title does (step 6.5). Down only, like Space:
            // held, it would open the search again and again.
            .onKeyPress(.return, phases: .down) { press in
                guard Self.isPlain(press) else { return .ignored }
                handleReturn(on: selection, open: open, completed: completed)
                return .handled
            }
            // Esc closes the panel, as it does from the add field: a text
            // field turns Esc into the action that closes it, but the list
            // gets Esc as a plain key, which the window only beeps at (seen
            // in step 6.1). So the list sends the action itself.
            .onKeyPress(.escape) {
                Self.closePanel()
                return .handled
            }
            // A row that leaves (a ticked task moving to "Completed", a
            // task deleted on the phone) hands the selection to the row
            // that takes its place.
            .onChange(of: rows) { old, new in
                selection = RowSelection.keep(selection, from: old, to: new)
            }
            // Back from the add field with Tab, the selection is where it
            // was, or still none.
            .onChange(of: listHasKeyboard) { _, hasKeyboard in
                Self.logger.debug("task list has the keyboard: \(hasKeyboard)")
            }
            // The smallest scroll that shows the whole selected row.
            .onChange(of: selection) { _, row in
                if let row {
                    scroller.scrollTo(row)
                }
            }
        }
    }

    /// The rows the keyboard can select, top to bottom: the open tasks,
    /// the title of "Completed", and the completed tasks while it is open.
    private static func rows(open: [TodoTask], completed: [TodoTask], showsCompleted: Bool) -> [PanelRow] {
        var rows = open.map { PanelRow.open($0.id) }
        if !completed.isEmpty {
            rows.append(.completedTitle)
            if showsCompleted {
                rows += completed.map { .completed($0.id) }
            }
        }
        return rows
    }

    /// The rows the panel shows now. At opening, whether there is a list
    /// to give the keyboard to.
    private func rows(of store: TodayStore) -> [PanelRow] {
        let kept = Set(lingering.keys)
        return Self.rows(
            open: store.openTasks(keeping: kept),
            completed: listsCompletedTasks ? store.completedTasks(keeping: kept) : [],
            showsCompleted: showsCompleted
        )
    }

    /// A key pressed without ⌘, ⌥ or ⌃, which belong to shortcuts. Shift
    /// is let through, and so are the flags macOS sets on the arrow keys
    /// themselves (`.function`, `.numericPad`).
    private static func isPlain(_ press: KeyPress) -> Bool {
        press.modifiers.isDisjoint(with: [.command, .option, .control])
    }

    /// Space on `row`: ticks or unticks its task, as a click on its
    /// checkbox does, or opens or closes "Completed".
    private func activate(_ row: PanelRow?, open: [TodoTask], completed: [TodoTask], in store: TodayStore) {
        switch row {
        case .open(let id):
            // A task just ticked is still among the open ones, struck
            // through: Space unticks it, like its checkbox.
            guard let task = open.first(where: { $0.id == id }), store.canChangeCompletion(of: task) else { return }
            setCompleted(!task.isCompleted, task, in: store)
        case .completed(let id):
            guard let task = completed.first(where: { $0.id == id }) else { return }
            setCompleted(false, task, in: store)
        case .completedTitle:
            showsCompleted.toggle()
        case nil:
            break
        }
    }

    /// Return on `row`: opens the To Do app on a search for its task's
    /// title, or, on the title of "Completed", opens or closes the section
    /// as Space does. With nothing selected, nothing, without a beep.
    private func handleReturn(on row: PanelRow?, open: [TodoTask], completed: [TodoTask]) {
        switch row {
        case .open(let id):
            guard let task = open.first(where: { $0.id == id }) else { return }
            openInToDo(task)
        case .completed(let id):
            guard let task = completed.first(where: { $0.id == id }) else { return }
            openInToDo(task)
        case .completedTitle:
            showsCompleted.toggle()
        case nil:
            break
        }
    }

    /// A click on the title of `task`, or Return on its row: opens the To
    /// Do app on a search for its title (step 6.5), and closes the panel,
    /// which would otherwise stay over To Do's window until a click outside
    /// it. Without the To Do app nothing opens, and the panel stays.
    private func openInToDo(_ task: TodoTask) {
        if ToDoAppLauncher.search(for: task.title) {
            Self.closePanel()
        }
    }

    /// Closes the panel: Esc, and each button that takes the person to To
    /// Do (step 6.5), as macOS's own panels close when they open another
    /// app.
    ///
    /// SwiftUI has no call that closes a `MenuBarExtra` (step 6.1). AppKit
    /// closes its window when the action `cancelOperation(_:)`, the action
    /// of Esc, reaches it. It is sent to the key window, which is the panel
    /// while it is used: straight there, whichever view has the keyboard,
    /// the list or the add field.
    static func closePanel() {
        NSApp.sendAction(#selector(NSResponder.cancelOperation(_:)), to: NSApp.keyWindow, from: nil)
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
                // To Do comes to the front: the panel's work is done.
                Self.closePanel()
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

/// A row the keyboard can select in the panel (§3.1, step 6.1), also the
/// `id` the panel scrolls to.
///
/// A task has one row among the open tasks and another among the completed
/// ones: when a ticked task moves to "Completed", its open row leaves, and
/// the selection goes to the row that takes its place
/// (`RowSelection.keep`) instead of following the task.
enum PanelRow: Hashable {
    case open(String)
    /// "Completed (2)": Space opens or closes the section.
    case completedTitle
    case completed(String)
}

#Preview {
    PanelView()
}
