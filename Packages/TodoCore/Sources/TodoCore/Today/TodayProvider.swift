import Foundation

/// Where today's tasks come from (PLAN.md §4.4): My Day through the
/// undocumented feed (`MyDayFeedProvider`, Mode A), or the official fallback
/// of tasks due today and overdue (`DueDateProvider`, step 6.2).
///
/// The sync engine (step 3.6) holds one and asks it for a refresh; it never
/// learns which API answered.
public protocol TodayProvider: Sendable {
    /// Reads the tasks of `day`, and gives a snapshot as soon as it has one.
    ///
    /// A provider may have a slow part. Mode A reads My Day in one request,
    /// then sometimes sweeps every list for the tasks due today, which takes
    /// seconds (G15). The first snapshot then comes right after the fast
    /// part, with the last known result of the slow one, and a second
    /// snapshot follows once the slow part is done; when someone is looking,
    /// one more comes in between, once the lists of the tasks already shown
    /// are read again. Read the sequence to its end, and show each snapshot
    /// as it comes: the last one is the fullest.
    ///
    /// Run one refresh at a time (the engine's rule, §4.2).
    ///
    /// - Parameters:
    ///   - day: the local day (`LocalDay(date:calendar:)`), never the UTC one.
    ///   - urgency: whether the slow part is to be read again now (§4.4):
    ///     when the panel opens or the person asks for a refresh, someone is
    ///     looking; otherwise it keeps its own rhythm.
    /// - Returns: one snapshot to three. The sequence throws only before the
    ///   first one, when the part that defines the day failed; the caller
    ///   then keeps the snapshot it has, and `RetryPolicy` says what the
    ///   error means. A failure of the slow part is not reported: its last
    ///   result stays, and a later refresh tries again.
    func snapshots(for day: LocalDay, urgency: ReadUrgency) -> AsyncThrowingStream<TodaySnapshot, any Error>

    /// A write of the app reached Microsoft and changed the task `taskID`
    /// (§4.6). A provider that keeps tasks from an earlier read applies it to
    /// them, so that its next snapshot does not show the task as it was.
    ///
    /// Mode A keeps the tasks due today between two sweeps, five minutes
    /// apart (§4.4): without this, a task due today ticked in the panel
    /// would come back unticked with the next refresh, and stay so until
    /// the next sweep.
    func apply(_ update: TaskUpdate, toTask taskID: String) async
}

/// Why a refresh reads, as far as the slow part of a provider cares
/// (`TodayProvider.snapshots(for:urgency:)`, PLAN.md §4.4): the due-today
/// sweep of Mode A costs a request per list, so it runs on a rhythm of its
/// own, and at once when someone is looking. In increasing order: a
/// refresh that is more urgent than the one under way gets one more after
/// it (`SyncEngine`).
public enum ReadUrgency: Comparable, Sendable {
    /// A timer, a wake, the network back, a new day, a write: the slow
    /// part when its own rhythm says (every five minutes for the sweep).
    case routine
    /// The panel just opened, or the person asked for a refresh (the
    /// settings' Refresh, step 6.3): the slow part too, unless its last try
    /// failed less than a minute ago, since the server may have asked for a
    /// wait (`Retry-After`).
    case now
}

/// What a write taught the app about a task (`TodayProvider.apply(_:toTask:)`).
public enum TaskUpdate: Hashable, Sendable {
    /// The task is now completed (`true`) or open (`false`).
    case setCompleted(Bool)
    /// The task no longer exists: Microsoft answered 404 to the write.
    case deleted
}
