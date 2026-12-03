import Foundation
import Observation
import os

/// Today's tasks as the panel shows them (PLAN.md §4.2): the last snapshot,
/// split into open and completed tasks.
///
/// At launch it shows the snapshot the last session saved, read
/// synchronously so that the panel has content the first time it opens
/// (§4.5). Each new snapshot replaces it, on screen and in `snapshot.json`.
/// A snapshot of another day than `today` is stale: the panel shows it
/// greyed until a refresh brings today's.
///
/// `@MainActor @Observable`, like `AccountStore`: the views read it, and
/// SwiftUI redraws them when `snapshot`, `today` or `status` changes.
/// `SyncEngine` hands it the snapshots, moves `today` on at midnight and
/// sets `status`; nothing else writes them.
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
    public internal(set) var today: LocalDay

    /// What the sync indicator says (§3.1). `SyncEngine` sets it.
    public internal(set) var status: SyncStatus = .idle

    private let cache: SnapshotStore

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// the kind of an error only.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "TodayStore"
    )

    /// Shows the snapshot saved in `cache`, if there is one.
    public init(cache: SnapshotStore, today: LocalDay) {
        self.cache = cache
        self.today = today
        snapshot = cache.load()
    }

    // MARK: What the panel shows

    /// The open tasks, in the order of My Day (§4.4).
    public var openTasks: [TodoTask] {
        snapshot?.tasks.filter { !$0.isCompleted } ?? []
    }

    /// The completed tasks, for the "Completed" section, in the order the
    /// snapshot has them.
    public var completedTasks: [TodoTask] {
        snapshot?.tasks.filter(\.isCompleted) ?? []
    }

    /// "3 remaining" in the header (§3.1): the open tasks shown, stale or not.
    public var remainingCount: Int {
        openTasks.count
    }

    /// Whether the snapshot shown is of another day than `today`: the cache
    /// of an earlier day at launch, or the day's tasks after midnight until
    /// a refresh succeeds. `false` with no snapshot.
    public var isStale: Bool {
        guard let snapshot else { return false }
        return snapshot.day != today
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

    /// Forgets the tasks, on screen and on disk: the account signed out
    /// (`AccountStore`), and they are not for whoever signs in next.
    public func forget() {
        snapshot = nil
        do {
            try cache.delete()
        } catch {
            Self.logger.error("snapshot not deleted: \(AccessCheck.summary(of: error), privacy: .public)")
        }
    }
}
