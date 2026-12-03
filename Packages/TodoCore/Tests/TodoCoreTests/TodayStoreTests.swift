import Foundation
import Testing
@testable import TodoCore

/// `@MainActor`, like `TodayStore`.
@MainActor
@Suite("Today store")
struct TodayStoreTests {
    @Test("At launch, the saved snapshot is shown at once")
    func launchShowsCache() throws {
        let folder = TemporaryDirectory()
        let snapshot = try fixtureSnapshot()
        try SnapshotStore(directory: folder.url).save(snapshot)

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == snapshot)
        #expect(!store.isStale)
    }

    @Test("Nothing saved: no tasks, nothing stale")
    func launchEmpty() {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.completedTasks.isEmpty)
        #expect(store.remainingCount == 0)
        #expect(!store.isStale)
    }

    @Test("Open and completed tasks keep the snapshot's order; the count is of the open ones")
    func split() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        let snapshot = try fixtureSnapshot()

        store.show(snapshot)

        #expect(store.openTasks == snapshot.tasks.filter { !$0.isCompleted })
        #expect(store.completedTasks == snapshot.tasks.filter { $0.isCompleted })
        // `fixtureSnapshot()`: eight open tasks, one completed.
        #expect(store.openTasks.count == 8)
        #expect(store.completedTasks.count == 1)
        #expect(store.remainingCount == 8)
    }

    @Test("A snapshot from yesterday is stale until today's arrives")
    func yesterdayIsStale() throws {
        let folder = TemporaryDirectory()
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))

        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        #expect(store.isStale)
        // Still shown, greyed by the panel.
        #expect(store.remainingCount == 8)

        store.show(try fixtureSnapshot())
        #expect(!store.isStale)
    }

    @Test("A snapshot from another day is stale, whichever way the day differs")
    func otherDayIsStale() throws {
        let folder = TemporaryDirectory()
        // The clock was set back: the snapshot is of tomorrow.
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: 1)))

        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).isStale)
    }

    @Test("At midnight, the snapshot on screen becomes stale")
    func midnight() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot())
        #expect(!store.isStale)

        store.today = fixtureDay.advanced(by: 1)

        #expect(store.isStale)
    }

    @Test("A new snapshot is shown, and saved for the next launch")
    func showSaves() throws {
        let folder = TemporaryDirectory()
        try SnapshotStore(directory: folder.url).save(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        let today = try fixtureSnapshot()

        store.show(today)

        #expect(store.snapshot == today)
        #expect(SnapshotStore(directory: folder.url).load() == today)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).snapshot == today)
    }

    @Test("A snapshot that cannot be saved is shown all the same")
    func showUnsaved() throws {
        let folder = TemporaryDirectory()
        // A file where the cache's folder should be: every save fails.
        try Data().write(to: folder.url)
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        let snapshot = try fixtureSnapshot()

        store.show(snapshot)

        #expect(store.snapshot == snapshot)
        #expect(store.remainingCount == 8)
    }

    @Test("Forgetting clears the screen and the file")
    func forget() throws {
        let folder = TemporaryDirectory()
        let store = TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay)
        store.show(try fixtureSnapshot(on: fixtureDay.advanced(by: -1)))

        store.forget()

        #expect(store.snapshot == nil)
        #expect(store.openTasks.isEmpty && store.remainingCount == 0)
        #expect(!store.isStale)
        #expect(folder.fileNames.isEmpty)
        #expect(TodayStore(cache: SnapshotStore(directory: folder.url), today: fixtureDay).snapshot == nil)
    }
}
