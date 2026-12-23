import Foundation
import Testing
// `@testable` reaches the models' memberwise initializers and the DTOs.
@testable import TodoCore

@Suite("Snapshot cache")
struct SnapshotStoreTests {
    @Test("A snapshot read back is the one saved, to the last fraction of a second")
    func roundTrip() throws {
        let folder = TemporaryDirectory()
        let store = SnapshotStore(directory: folder.url)
        let snapshot = try fixtureSnapshot()

        try store.save(snapshot)

        #expect(store.load() == snapshot)
        // Every source, and a snapshot with nothing in it.
        for source in [TodaySnapshot.Source.dueDate, .dueDateFallback] {
            let empty = TodaySnapshot(day: fixtureDay, tasks: [], lists: [], source: source, fetchedAt: snapshot.fetchedAt)
            try store.save(empty)
            #expect(store.load() == empty)
        }
    }

    @Test("The fixture snapshot holds every shape the cache must keep")
    func fixtureCoversShapes() throws {
        // Without them, the round trip above would prove less than it says.
        let tasks = try fixtureSnapshot().tasks
        #expect(tasks.contains { $0.isCompleted })
        #expect(tasks.contains { !$0.isInMyDay })
        #expect(tasks.contains { $0.myDayOrder != nil } && tasks.contains { $0.myDayOrder == nil })
        #expect(tasks.contains { $0.dueDay != nil } && tasks.contains { $0.dueDay == nil })
        #expect(tasks.contains { $0.reminderDate != nil })
        #expect(tasks.contains { $0.isRecurring })
        // A creation date with fractions of a second.
        let created = tasks.compactMap(\.createdAt)
        #expect(created.contains { $0.timeIntervalSinceReferenceDate.rounded() != $0.timeIntervalSinceReferenceDate })
        let lists = try fixtureSnapshot().lists
        #expect(lists.contains { $0.wellKnown == .defaultList } && lists.contains { $0.wellKnown == .flaggedEmails })
        #expect(lists.contains { $0.wellKnown == nil })
    }

    @Test("No file: no snapshot, no error, and the folder need not exist")
    func noFile() {
        let folder = TemporaryDirectory()
        #expect(SnapshotStore(directory: folder.url).load() == nil)
    }

    @Test("A file that cannot be decoded is ignored and deleted", arguments: [
        "not json at all",
        "",
        // Valid JSON, but not a snapshot: a file of an older version of the models.
        "{}",
        // A snapshot whose day does not exist.
        #"{"day":"2026-02-30","tasks":[],"lists":[],"source":"myDay","fetchedAt":0}"#,
        // A source the app does not know.
        #"{"day":"2026-11-15","tasks":[],"lists":[],"source":"elsewhere","fetchedAt":0}"#,
    ])
    func corruptFile(content: String) throws {
        let folder = TemporaryDirectory()
        let store = SnapshotStore(directory: folder.url)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: store.fileURL)

        #expect(store.load() == nil)
        #expect(folder.fileNames.isEmpty)
    }

    @Test("A save replaces the last file and leaves no other one")
    func saveReplaces() throws {
        let folder = TemporaryDirectory()
        let store = SnapshotStore(directory: folder.url)
        let first = try fixtureSnapshot()
        let second = try fixtureSnapshot(on: fixtureDay.advanced(by: 1))

        try store.save(first)
        try store.save(second)

        #expect(store.load() == second)
        #expect(folder.fileNames == ["snapshot.json"])
    }

    @Test("Deleting removes the file; deleting again is no error")
    func delete() throws {
        let folder = TemporaryDirectory()
        let store = SnapshotStore(directory: folder.url)
        try store.save(try fixtureSnapshot())

        try store.delete()
        #expect(store.load() == nil)
        #expect(folder.fileNames.isEmpty)
        try store.delete()
    }

    @Test("A folder that cannot be made fails the save, and is not mistaken for a snapshot")
    func saveFails() throws {
        let folder = TemporaryDirectory()
        // A file where the cache's folder should be.
        try Data().write(to: folder.url)
        let store = SnapshotStore(directory: folder.url)

        #expect(throws: (any Error).self) { try store.save(try fixtureSnapshot()) }
        #expect(store.load() == nil)
    }
}

// MARK: - Helpers

/// The day of `myday_feed.json`. The force unwrap is on a valid date.
let fixtureDay = LocalDay(year: 2026, month: 11, day: 15)!

/// A snapshot as a refresh from My Day makes it, from the M0 fixtures: the
/// seven tasks of `myday_feed.json` (one completed, two without order); the
/// task of `myday_feed_due_recurring.json`, the only one with a due date and
/// a recurrence, read for its own day; one open task from Graph that the
/// feed does not have (a task due today, as far as the snapshot is
/// concerned); and every list of `graph_lists.json`. Eight open tasks, one
/// completed.
func fixtureSnapshot(on day: LocalDay = fixtureDay) throws -> TodaySnapshot {
    let feed = try feedTasks(fixtureData("myday_feed"), day: fixtureDay)
        + feedTasks(fixtureData("myday_feed_due_recurring"), day: fixtureDay.advanced(by: -1))
    let feedIDs = Set(feed.map(\.id))
    let fromGraph = try #require(try graphTasks(fixtureData("graph_tasks_open")).first { !feedIDs.contains($0.id) })
    let lists = try JSONDecoder().decode(GraphPage<GraphTaskList>.self, from: fixtureData("graph_lists")).value
    return TodaySnapshot(
        day: day,
        tasks: MyDayFeedProvider.ordered(feed + [fromGraph]),
        lists: lists.map(TaskList.init(graph:)),
        source: .myDay,
        // Fractions that a text date with milliseconds would round.
        fetchedAt: Date(timeIntervalSinceReferenceDate: 816_000_000.123_456_789)
    )
}
