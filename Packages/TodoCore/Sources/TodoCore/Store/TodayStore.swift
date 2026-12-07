import Foundation
import Observation
import os

/// Today's tasks as the panel shows them (PLAN.md §4.2): the last snapshot
/// with the changes made in the panel applied over it (`Overlay`), split
/// into open and completed tasks.
///
/// At launch it shows the snapshot the last session saved, read
/// synchronously so that the panel has content the first time it opens
/// (§4.5). Each new snapshot replaces it, on screen and in `snapshot.json`.
/// A snapshot of another day than `today` is stale: the panel shows it
/// greyed until a refresh brings today's.
///
/// A tick or an untick (`setCompleted(_:for:)`), or a new task (`add(title:)`),
/// shows at once and joins the queue of pending operations, which
/// `SyncEngine` sends one at a time, oldest first (§4.6). An operation
/// leaves the screen only once a refresh that started after Microsoft's
/// answer has brought a new snapshot: until then, the snapshot on screen
/// may predate the change, and the row would flicker back.
///
/// The operations not answered yet are saved in `outbox.json` each time
/// they change, and read back at launch (step 4.4): a tick made offline, or
/// a task added just before a quit, is sent at the next launch.
///
/// A change Microsoft refuses for good stays known, in memory, so that its
/// row says so with "Retry" (`failure(of:)`, `retry(_:)`, step 4.5).
///
/// The settings' Refresh asks it for a refresh (`refresh()`), which the app
/// hands to `SyncEngine` (step 6.3).
///
/// `@MainActor @Observable`, like `AccountStore`: the views read it, and
/// SwiftUI redraws them when the snapshot, the operations, `today` or
/// `status` change. `SyncEngine` hands it the snapshots, moves `today` on at
/// midnight, sets `status` and takes the operations it sends; the panel
/// adds operations.
@MainActor
@Observable
public final class TodayStore {
    /// The last snapshot: the cache's at launch, then each refresh's. `nil`
    /// before the first refresh when nothing was cached, and after sign-out.
    public private(set) var snapshot: TodaySnapshot?

    /// The day of the person at the Mac, from `LocalDay(date:calendar:)`.
    /// Stored rather than read from the clock, so that SwiftUI sees it
    /// change: a snapshot becomes stale at midnight even when no refresh
    /// can run. `SyncEngine` sets it when the day changes.
    ///
    /// A new day also forgets the changes Microsoft refused: they were
    /// about the day before.
    public internal(set) var today: LocalDay {
        didSet {
            if today != oldValue, !refused.isEmpty {
                refused = []
            }
        }
    }

    /// What the sync indicator says (§3.1). `SyncEngine` sets it.
    public internal(set) var status: SyncStatus = .idle

    // MARK: Pending operations, oldest first (§4.6)

    /// Answered by Microsoft for good, each with the number of the last
    /// refresh that had started then: shown until a later refresh brings a
    /// snapshot (`clearSettled(before:)`).
    private(set) var settled: [(operation: PendingOperation, lastRefresh: Int)] = []
    /// The operation `SyncEngine` is sending.
    private(set) var sending: PendingOperation?
    /// The operations not sent yet.
    private(set) var queued: [PendingOperation] = []
    /// Refused by Microsoft for good (§4.6), oldest first: each row shows
    /// its refusal until "Retry", a new tick or untick of its task, the next
    /// day, or a sign-out. Not saved: a quit forgets them too.
    ///
    /// A refused tick or untick is no longer applied, so its row shows what
    /// the snapshot says. A refused create still is, so its row stays with
    /// its title for "Retry": with the task Graph made if My Day refused it,
    /// under its temporary ID if Graph did.
    private(set) var refused: [PendingOperation] = []
    /// How many operations the panel has queued so far. `SyncEngine`
    /// watches it to send them: a count that only the panel moves, so that
    /// the engine's own changes to the queue (taking an operation, putting
    /// one back after a failure) do not wake it again.
    private(set) var operationsAdded = 0

    /// Changes were given up because they could not reach Microsoft within
    /// 24 hours (§4.6), and the panel has not shown it yet: it says so
    /// until it closes (`acknowledgeExpiredChanges()`).
    public private(set) var hasExpiredChanges = false

    /// How many times the person asked for a refresh (`refresh()`). The app
    /// watches it and asks `SyncEngine`; only `refresh()` moves it.
    public private(set) var refreshesRequested = 0

    private let cache: SnapshotStore
    private let outbox: Outbox
    /// Where a new task goes: the list chosen in the settings when it is
    /// added (step 6.3). `nil` in tests that do not choose: the default list.
    private let preferences: Preferences?
    /// Dates the operations.
    private let now: @Sendable () -> Date

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// the kind of an error only.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "TodayStore"
    )

    /// Shows the snapshot saved in `cache`, if there is one, with the
    /// changes saved in `outbox` applied over it; `SyncEngine` sends them
    /// once it starts.
    ///
    /// - Parameters:
    ///   - preferences: the settings, for the list a new task goes to.
    ///   - now: the clock that dates the operations; tests pass their own.
    public init(
        cache: SnapshotStore,
        outbox: Outbox,
        today: LocalDay,
        preferences: Preferences? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.cache = cache
        self.outbox = outbox
        self.today = today
        self.preferences = preferences
        self.now = now
        snapshot = cache.load()
        // The one being sent at quit goes again first: the file keeps it
        // first. Sending one again is safe (`nextOperationToSend()`).
        queued = outbox.load()
    }

    // MARK: What the panel shows

    /// The open tasks, in the order of My Day (§4.4), with the changes made
    /// in the panel: a task added there is on top until the snapshot has it.
    public var openTasks: [TodoTask] {
        overlay.tasks.filter { !$0.isCompleted }
    }

    /// The completed tasks, for the "Completed" section, in the order the
    /// snapshot has them; a task just ticked comes first.
    public var completedTasks: [TodoTask] {
        overlay.tasks.filter(\.isCompleted)
    }

    /// The open tasks as the panel lists them while some ticks are fresh
    /// (§3.1): the tasks of `ticked` that are now completed stay among the
    /// open ones, where they were before their tick. The panel keeps a
    /// ticked task there for 1.5 s, struck through, then lets it go.
    public func openTasks(keeping ticked: Set<String>) -> [TodoTask] {
        guard !ticked.isEmpty else { return openTasks }
        // The same overlay without these ticks: the tasks are still open
        // there, in their place.
        let unticked = Overlay(operations.filter { !$0.ticks(oneOf: ticked) }, on: snapshot, today: today).tasks
        let current = Dictionary(overlay.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return unticked.filter { !$0.isCompleted }.compactMap { current[$0.id] }
    }

    /// The completed tasks without those `openTasks(keeping:)` lists among
    /// the open ones.
    public func completedTasks(keeping ticked: Set<String>) -> [TodoTask] {
        guard !ticked.isEmpty else { return completedTasks }
        let listedAsOpen = Set(openTasks(keeping: ticked).map(\.id))
        return completedTasks.filter { !listedAsOpen.contains($0.id) }
    }

    /// "3 remaining" in the header (§3.1): the open tasks shown, stale or not.
    /// A ticked task no longer counts, even while it stays in its place.
    public var remainingCount: Int {
        openTasks.count
    }

    /// Every operation applied over the snapshot, oldest first: the refused
    /// creates, whose rows stay for "Retry", then the others.
    private var operations: [PendingOperation] {
        refused.filter(\.isCreate) + settled.map(\.operation) + unanswered
    }

    /// The operations Microsoft has not answered for good: what the outbox
    /// keeps, in the order they go.
    private var unanswered: [PendingOperation] {
        (sending.map { [$0] } ?? []) + queued
    }

    /// The snapshot with the operations applied. Computed again at each
    /// read: a few dozen tasks and a handful of operations.
    private var overlay: Overlay {
        Overlay(operations, on: snapshot, today: today)
    }

    /// Whether the snapshot shown is of another day than `today`: the cache
    /// of an earlier day at launch, or the day's tasks after midnight until
    /// a refresh succeeds. `false` with no snapshot.
    public var isStale: Bool {
        guard let snapshot else { return false }
        return snapshot.day != today
    }

    /// Why Microsoft refused the last change made to `task`, for its row;
    /// `nil` when nothing was refused (§4.6, step 4.5).
    ///
    /// A new task whose second step was refused is "not in My Day" while
    /// the panel shows My Day. While it lists tasks by due date, "Retry"
    /// gives the task today's date instead (step 6.2), so the row only says
    /// that the change could not be saved.
    public func failure(of task: TodoTask) -> ChangeFailure? {
        guard let operation = refused.last(where: { $0.taskID == task.id }) else { return nil }
        if case .create(_, _, _, _?) = operation.change, snapshot?.source.isMyDay ?? true {
            return .notInMyDay
        }
        return .notSaved
    }

    /// Whether `task` can be ticked or unticked: not a new task Graph
    /// refused to create, which exists nowhere but in the panel. "Retry"
    /// sends it again first.
    public func canChangeCompletion(of task: TodoTask) -> Bool {
        !refused.contains { $0.taskID == task.id && $0.isUncreated }
    }

    // MARK: What the panel does

    /// Ticks or unticks `task` (§3.1): the panel shows it at once, and
    /// `SyncEngine` sends it to Microsoft.
    ///
    /// A change that undoes one still waiting to be sent removes it instead
    /// of joining the queue: a tick and its untick made offline then send
    /// nothing, and the server creates no new occurrence of a recurring task
    /// (G16). Unless the snapshot changed meanwhile: then removing it would
    /// not show what the person asked for, and the new change is queued.
    ///
    /// A tick or an untick refused earlier is forgotten: the new change
    /// replaces it, and the row no longer says it could not be saved.
    public func setCompleted(_ isCompleted: Bool, for task: TodoTask) {
        guard canChangeCompletion(of: task) else { return }
        guard let shown = overlay.tasks.first(where: { $0.id == task.id }), shown.isCompleted != isCompleted else {
            // Not shown, or already so: a second click before the redraw.
            return
        }
        refused.removeAll { $0.taskID == task.id && $0.isCompletionChange }
        if let index = queued.lastIndex(where: { $0.taskID == task.id }), queued[index].isCompletionChange {
            var without = queued
            without.remove(at: index)
            let undone = Overlay(settled.map(\.operation) + (sending.map { [$0] } ?? []) + without, on: snapshot, today: today)
            if undone.tasks.first(where: { $0.id == task.id })?.isCompleted == isCompleted {
                queued = without
                saveOutbox()
                return
            }
        }
        let change: PendingOperation.Change =
            isCompleted
            ? .complete(taskID: task.id, listID: task.listID)
            : .uncomplete(taskID: task.id, listID: task.listID)
        queued.append(PendingOperation(change, at: now()))
        saveOutbox()
        operationsAdded += 1
    }

    /// Adds a task titled `title` to My Day (§3.1, step 4.3): it shows at
    /// the top at once, and `SyncEngine` creates it in the list chosen in
    /// the settings at this moment (step 6.3), the default list unless the
    /// person chose another, then puts it at the top of My Day. Changing
    /// the setting afterwards does not move a task already added and not
    /// sent yet.
    ///
    /// The title is made one line (`taskTitle(from:)`): a text pasted with
    /// line breaks gives one task, not a title Microsoft would show on
    /// several lines. Nothing is left, and nothing is added.
    ///
    /// - Returns: whether a task was added, so that the field clears only
    ///   then.
    @discardableResult
    public func add(title: String) -> Bool {
        let title = Self.taskTitle(from: title)
        guard !title.isEmpty else { return false }
        queued.append(.create(title: title, in: preferences?.newTaskList?.id, at: now()))
        saveOutbox()
        operationsAdded += 1
        return true
    }

    /// The title of a new task from what was typed or pasted (step 5.3):
    /// each line break, with the spaces and tabs around it, becomes one
    /// space; blank lines go; the ends are trimmed. Spaces inside a line
    /// stay as typed.
    ///
    /// A text field keeps the line breaks of a pasted text, even when it
    /// shows one line.
    static func taskTitle(from text: String) -> String {
        // `isNewline` covers every line break, `\r\n` (one `Character`) and
        // the Unicode line and paragraph separators included.
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Sends again the change Microsoft refused on `task` (its row's
    /// "Retry"): it joins the queue as a new change, made now, so its
    /// 24 hours start again. A new task goes to the top again; one My Day
    /// refused is only put in My Day, since Graph has it already.
    public func retry(_ task: TodoTask) {
        guard let index = refused.lastIndex(where: { $0.taskID == task.id }) else { return }
        let operation = refused.remove(at: index)
        queued.append(PendingOperation(operation.change, at: now()))
        saveOutbox()
        operationsAdded += 1
    }

    /// Asks for a refresh now: the settings' Refresh (§3.3, step 6.3). The
    /// app hands it to `SyncEngine` (`SyncEngine.Reason.requested`), which
    /// does nothing while nobody is signed in, or while the server's
    /// `Retry-After` wait runs.
    public func refresh() {
        refreshesRequested += 1
    }

    /// The panel has shown that changes were given up (`hasExpiredChanges`):
    /// it closed.
    public func acknowledgeExpiredChanges() {
        if hasExpiredChanges {
            hasExpiredChanges = false
        }
    }

    // MARK: What the sync engine does

    /// The operation to send next: the one being sent, if the engine stopped
    /// before its answer (a sign-out that failed stops it and starts it
    /// again), otherwise the oldest one queued, which becomes the one being
    /// sent. Sending one again is safe: each sets a value (§4.6), and a
    /// create whose `POST` may have gone asks Graph first.
    ///
    /// The outbox is not saved: it keeps the operation being sent first,
    /// then the queue, which this does not reorder.
    func nextOperationToSend() -> PendingOperation? {
        if let sending { return sending }
        guard !queued.isEmpty else { return nil }
        sending = queued.removeFirst()
        return sending
    }

    /// Microsoft has answered `id` for good: done, or the task is gone. It
    /// stays on screen until a refresh numbered above `lastRefresh` brings
    /// a snapshot: the one on screen, and one being read, may predate it.
    func settleSending(_ id: UUID, lastRefresh: Int) {
        guard let operation = sending, operation.id == id else { return }
        sending = nil
        settled.append((operation, lastRefresh))
        saveOutbox()
    }

    /// Graph created the task of the create `id`, which is being sent: the
    /// row shows it under the server's ID from now on, and the changes
    /// queued on its temporary ID go to the server's task. What is left to
    /// send of `id` is its second step, My Day.
    func recordCreated(_ id: UUID, as address: TaskAddress) {
        guard var operation = sending, operation.id == id,
              case .create(let localID, let title, let listID, nil) = operation.change
        else { return }
        operation.change = .create(localID: localID, title: title, listID: listID, created: address)
        operation.maybeCreatedSince = nil
        sending = operation
        queued = queued.map { $0.retargeted(from: localID, to: address) }
        saveOutbox()
    }

    /// The create `id`, being sent, may make its task from `date` on: its
    /// `POST` is about to go (§4.6). Saved before the request leaves, so
    /// that if the app quits before the answer, the next try asks Graph for
    /// the task before it creates another. `nil`: the request made nothing
    /// after all (it never reached Graph), and the next try need not ask.
    func recordCreateAttempt(_ id: UUID, at date: Date?) {
        guard var operation = sending, operation.id == id, case .create(_, _, _, nil) = operation.change else { return }
        operation.maybeCreatedSince = date
        sending = operation
        saveOutbox()
    }

    /// Microsoft refused `id` for good: it leaves the queue and its row says
    /// so (`failure(of:)`). A refused tick or untick no longer shows, so the
    /// row shows what the snapshot says; it replaces an earlier refused one
    /// of the same task. A new task stays on screen, with its title.
    func refuseSending(_ id: UUID) {
        guard let operation = removeSending(id) else { return }
        if operation.isCompletionChange {
            refused.removeAll { $0.taskID == operation.taskID && $0.isCompletionChange }
        }
        refused.append(operation)
    }

    /// `id` could not reach Microsoft within 24 hours (§4.6): dropped, with
    /// no row to say so, and the panel says it once (`hasExpiredChanges`).
    func expireSending(_ id: UUID) {
        guard removeSending(id) != nil else { return }
        hasExpiredChanges = true
    }

    /// Takes `id` out of the queue for good. A task that was never created
    /// takes the changes made to it since with it: they have no task to go
    /// to.
    private func removeSending(_ id: UUID) -> PendingOperation? {
        guard let operation = sending, operation.id == id else { return nil }
        sending = nil
        if case .create(let localID, _, _, nil) = operation.change {
            queued.removeAll { $0.taskID == localID }
        }
        saveOutbox()
        return operation
    }

    /// `id` will be tried again: back to the front of the queue. The outbox
    /// is not saved: the order of what it keeps does not change.
    func requeueSending(_ id: UUID) {
        guard let operation = sending, operation.id == id else { return }
        sending = nil
        queued.insert(operation, at: 0)
    }

    /// A snapshot of the refresh numbered `refresh` is on screen: the
    /// operations settled before that refresh started are in it.
    func clearSettled(before refresh: Int) {
        settled.removeAll { $0.lastRefresh < refresh }
    }

    /// The largest My Day order (`CommittedOrder`, S4) of the snapshot's
    /// tasks if the snapshot is of `day`, completed tasks included: the top
    /// of My Day, which a new task goes above (decision 27). `nil` when no
    /// task has one, or the snapshot is of another day, whose My Day is not
    /// `day`'s.
    func topMyDayOrder(on day: LocalDay) -> Date? {
        guard let snapshot, snapshot.day == day else { return nil }
        return snapshot.tasks.compactMap(\.myDayOrder).max()
    }

    // MARK: Changes

    /// Shows `snapshot` in place of the last one, and saves it for the next
    /// launch. A snapshot that cannot be saved is shown all the same: the
    /// cache only matters at the next launch.
    ///
    /// The file is written here, on the main actor: it holds a few dozen
    /// tasks and takes well under a millisecond, and one writer on one actor
    /// cannot save an older snapshot over a newer one.
    public func show(_ snapshot: TodaySnapshot) {
        self.snapshot = snapshot
        do {
            try cache.save(snapshot)
        } catch {
            Self.logger.error("snapshot not saved: \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }

    /// Forgets the tasks, on screen and on disk, and the changes not sent,
    /// in memory and in the outbox: the account signed out (`AccountStore`),
    /// and they are not for whoever signs in next.
    public func forget() {
        snapshot = nil
        settled = []
        sending = nil
        queued = []
        refused = []
        hasExpiredChanges = false
        do {
            try cache.delete()
        } catch {
            Self.logger.error("snapshot not deleted: \(AccessCheck.summary(of: error), privacy: .public)")
        }
        do {
            try outbox.delete()
        } catch {
            Self.logger.error("outbox not deleted: \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }

    /// Saves the operations Microsoft has not answered yet, after each
    /// change to them. Like the snapshot, on the main actor: a few
    /// operations take well under a millisecond. A queue that cannot be
    /// saved is still sent: only a quit before then would lose it.
    private func saveOutbox() {
        do {
            try outbox.save(unanswered)
        } catch {
            Self.logger.error("outbox not saved: \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }
}

/// Why a change made in the panel did not reach Microsoft, as its row says
/// it (§4.6, step 4.5). Not a sentence: `TodoCore` holds no user-visible
/// text (decision 18).
public enum ChangeFailure: Equatable, Sendable {
    /// Microsoft refused it: "Could not save", and "Retry".
    case notSaved
    /// Graph created the new task in its list, and My Day refused
    /// it: "Not in My Day", and "Retry" asks My Day again.
    case notInMyDay
}

extension PendingOperation {
    /// A tick or an untick, as opposed to a create or a change of My Day.
    var isCompletionChange: Bool {
        switch change {
        case .complete, .uncomplete: true
        case .create, .addToMyDay: false
        }
    }

    /// The creation of a task, whatever became of it.
    var isCreate: Bool {
        if case .create = change { true } else { false }
    }

    /// A create whose task Graph has not made: it exists only in the panel.
    var isUncreated: Bool {
        if case .create(_, _, _, nil) = change { true } else { false }
    }

    /// Whether this ticks one of the tasks `ids`.
    func ticks(oneOf ids: Set<String>) -> Bool {
        if case .complete(let taskID, _) = change { ids.contains(taskID) } else { false }
    }
}
