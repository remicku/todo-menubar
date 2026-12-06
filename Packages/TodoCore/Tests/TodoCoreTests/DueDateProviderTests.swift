import Foundation
import Testing
@testable import TodoCore

@Suite("Due-date provider")
struct DueDateProviderTests {
    /// The provider, wired to a fake Graph and its sign-in server, and a clock.
    struct Harness {
        /// 08:00 UTC, 09:00 in Paris, on November 15, 2026.
        static let start = Date(timeIntervalSince1970: 1_794_729_600)
        /// The force unwraps are on valid dates.
        static let today = LocalDay(year: 2026, month: 11, day: 15)!
        static let tomorrow = LocalDay(year: 2026, month: 11, day: 16)!

        /// The default list, a list of the person's, and the flagged emails.
        static let lists = [
            GraphTaskList(id: "fake-id-0001", displayName: "Tâches", wellknownListName: "defaultList"),
            GraphTaskList(id: "fake-id-0002", displayName: "List A", wellknownListName: "none"),
            GraphTaskList(id: "fake-id-0035", displayName: "Flagged Emails", wellknownListName: "flaggedEmails"),
        ]

        let graph: FakeGraph
        let http: FakeHTTPClient
        let clock = TestClock(start)
        let provider: DueDateProvider

        /// - Parameters:
        ///   - tasks: what Graph holds in each list. It ignores the request's
        ///     filter: the provider's own check keeps the right ones.
        ///   - snapshot: what the last session saved.
        init(tasks: [String: [FakeGraph.TaskEntry]], remembering snapshot: TodaySnapshot? = nil) {
            let graph = FakeGraph(lists: Self.lists, tasks: tasks)
            self.graph = graph
            http = FakeHTTPClient(responder: { try graph.answer($0) })
            let oauth = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let api = AuthorizedClient(http: http, tokens: AccessTokenProvider(client: oauth, store: TestTokenStore()))
            let clock = clock
            provider = DueDateProvider(graph: GraphAPI(client: api), remembering: snapshot, now: { clock.now() })
        }

        /// Every snapshot of one refresh: one, the provider has no slow part.
        func refreshed(_ day: LocalDay = Harness.today) async throws -> TodaySnapshot {
            var snapshots: [TodaySnapshot] = []
            for try await snapshot in provider.snapshots(for: day, panelOpened: false) {
                snapshots.append(snapshot)
            }
            #expect(snapshots.count == 1)
            return try #require(snapshots.first)
        }

        /// Moves the clock `seconds` forward.
        func wait(_ seconds: TimeInterval) {
            clock.set(clock.now().addingTimeInterval(seconds))
        }

        /// Changes the task `id` of the list A as Graph holds it.
        func change(_ id: String, _ body: @escaping @Sendable (inout FakeGraph.TaskEntry) -> Void) {
            graph.change { state in
                state.tasks["fake-id-0002"] = state.tasks["fake-id-0002"]?.map { task in
                    var task = task
                    if task.id == id { body(&task) }
                    return task
                }
            }
        }
    }

    /// A task of the list A, due on `due` as Graph writes it for Paris (G12).
    static func task(_ id: String, due: String? = "2026-11-14T23:00:00.0000000", created: String? = nil) -> FakeGraph.TaskEntry {
        FakeGraph.TaskEntry(id: id, dueDateTime: due, createdDateTime: created)
    }

    // MARK: What is listed

    @Test("Open tasks due today or earlier are listed; later, undated and completed ones are not")
    func dueFilter() async throws {
        var completed = Self.task("fake-id-0104")
        completed.status = "completed"
        let harness = Harness(tasks: ["fake-id-0002": [
            Self.task("fake-id-0100"),                                   // today
            Self.task("fake-id-0101", due: "2026-11-09T23:00:00.0000000"), // November 10
            Self.task("fake-id-0102", due: "2026-11-15T23:00:00.0000000"), // tomorrow
            Self.task("fake-id-0103", due: nil),
            completed,
        ]])

        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.map(\.id) == ["fake-id-0101", "fake-id-0100"])
        #expect(snapshot.tasks.map(\.dueDay) == [try day(2026, 11, 10), Harness.today])
        #expect(snapshot.tasks.allSatisfy { !$0.isCompleted && !$0.isInMyDay })
        #expect(snapshot.day == Harness.today)
        #expect(snapshot.source == .dueDate)
        #expect(snapshot.fetchedAt == Harness.start)
        // The lists of its tasks, with their names.
        #expect(snapshot.lists == [TaskList(id: "fake-id-0002", name: "List A", wellKnown: nil)])
    }

    @Test("Graph is asked for the open tasks due from 2000 to the end of today, in every list but the flagged emails")
    func request() async throws {
        let harness = Harness(tasks: [:])

        _ = try await harness.refreshed()

        let swept = await harness.http.requests.filter { $0.sweptListID != nil }
        // Two at a time: they may arrive in either order.
        #expect(swept.count == 2)
        #expect(Set(swept.compactMap(\.sweptListID)) == ["fake-id-0001", "fake-id-0002"])
        let filters = swept.map { request in
            URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "$filter" }?.value
        }
        let expected = "status ne 'completed' and dueDateTime/dateTime ge '2000-01-01T00:00:00Z'"
            + " and dueDateTime/dateTime le '2026-11-15T11:59:59Z'"
        #expect(filters == [expected, expected])
        // The lists are read at each refresh: a list made on the phone is swept at once.
        _ = try await harness.refreshed()
        #expect(await harness.http.requests.filter(\.readsLists).count == 2)
    }

    @Test("Most overdue first, then oldest first; a task without creation date after the dated ones of its day")
    func order() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [
            Self.task("fake-id-0100", created: "2026-11-14T08:00:00Z"),
            Self.task("fake-id-0101"),
            Self.task("fake-id-0102", created: "2026-11-01T08:00:00Z"),
            Self.task("fake-id-0103", due: "2026-11-13T23:00:00.0000000", created: "2026-11-14T09:00:00Z"),
            Self.task("fake-id-0104", due: "2026-10-31T23:00:00.0000000"),
        ]])

        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.map(\.id) == ["fake-id-0104", "fake-id-0103", "fake-id-0102", "fake-id-0100", "fake-id-0101"])
    }

    // MARK: The app's writes

    @Test("A task ticked in the panel stays among the completed ones for the day; unticked, it is open again")
    func tickedStays() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [
            Self.task("fake-id-0100"),
            Self.task("fake-id-0101", due: "2026-11-09T23:00:00.0000000"),
        ]])
        _ = try await harness.refreshed()

        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.change("fake-id-0100") { $0.status = "completed" }
        harness.wait(10)
        let ticked = try await harness.refreshed()

        #expect(ticked.tasks.map(\.id) == ["fake-id-0101", "fake-id-0100"])
        #expect(ticked.tasks.map(\.isCompleted) == [false, true])

        harness.wait(10)
        await harness.provider.apply(.setCompleted(false), toTask: "fake-id-0100")
        harness.change("fake-id-0100") { $0.status = "notStarted" }
        harness.wait(10)
        let unticked = try await harness.refreshed()

        #expect(unticked.tasks.map(\.id) == ["fake-id-0101", "fake-id-0100"])
        #expect(unticked.tasks.allSatisfy { !$0.isCompleted })
    }

    @Test("The latest task ticked comes first among the completed ones")
    func completedOrder() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100"), Self.task("fake-id-0101")]])
        _ = try await harness.refreshed()

        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0101")
        harness.graph.change { $0.tasks["fake-id-0002"] = [] }
        harness.wait(10)

        #expect(try await harness.refreshed().tasks.map(\.id) == ["fake-id-0101", "fake-id-0100"])
    }

    @Test("A task unticked on the phone after its tick in the panel is open again")
    func untickedElsewhere() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100")]])
        _ = try await harness.refreshed()
        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.wait(10)

        // Graph still has it open: the phone unticked it after the tick.
        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.map(\.id) == ["fake-id-0100"])
        #expect(snapshot.tasks.allSatisfy { !$0.isCompleted })
    }

    @Test("A change confirmed while a read runs wins over what that read found", arguments: [TaskUpdate.setCompleted(true), .deleted])
    func changeDuringRead(update: TaskUpdate) async throws {
        let harness = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100"), Self.task("fake-id-0101")]])
        _ = try await harness.refreshed()
        let before = await harness.http.requests.count

        // The read starts, Graph answers as before the change, and the
        // change is confirmed before the answer arrives.
        await harness.http.hold()
        let read = Task { try await harness.refreshed() }
        await harness.http.waitForRequests(before + 1)
        harness.wait(1)
        await harness.provider.apply(update, toTask: "fake-id-0100")
        await harness.http.release()
        let snapshot = try await read.value

        switch update {
        case .setCompleted:
            #expect(snapshot.tasks.map(\.id) == ["fake-id-0101", "fake-id-0100"])
            #expect(snapshot.tasks.map(\.isCompleted) == [false, true])
        case .deleted:
            #expect(snapshot.tasks.map(\.id) == ["fake-id-0101"])
        }
    }

    @Test("A tick on a task this provider never showed is not kept")
    func unknownTask() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100")]])
        _ = try await harness.refreshed()

        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0999")
        harness.wait(10)

        #expect(try await harness.refreshed().tasks.map(\.id) == ["fake-id-0100"])
    }

    @Test("The next day, the tasks ticked the day before are forgotten")
    func newDay() async throws {
        let harness = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100"), Self.task("fake-id-0101")]])
        _ = try await harness.refreshed()
        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.change("fake-id-0100") { $0.status = "completed" }
        harness.wait(16 * 60 * 60)

        let snapshot = try await harness.refreshed(Harness.tomorrow)

        #expect(snapshot.day == Harness.tomorrow)
        #expect(snapshot.tasks.map(\.id) == ["fake-id-0101"])
    }

    @Test("After a quit, the tasks ticked today on this Mac are still listed as completed", arguments: [
        TodaySnapshot.Source.dueDate,
        .dueDateFallback,
    ])
    func rememberedAfterQuit(source: TodaySnapshot.Source) async throws {
        // What the last session saved: one open task, one ticked in the panel.
        let saved = try await Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100"), Self.task("fake-id-0101")]])
            .refreshed()
        let ticked = try #require(saved.tasks.last.map { task in
            TodoTask(
                id: task.id, listID: task.listID, title: task.title, isCompleted: true, importance: task.importance,
                dueDay: task.dueDay, reminderDate: nil, isReminderOn: false, createdAt: task.createdAt,
                myDayOrder: nil, isRecurring: false, isInMyDay: false
            )
        })
        let snapshot = TodaySnapshot(
            day: Harness.today, tasks: [saved.tasks[0], ticked], lists: saved.lists, source: source,
            fetchedAt: Harness.start.addingTimeInterval(-60)
        )
        // The relaunch: Graph lists the open task only.
        let harness = Harness(tasks: ["fake-id-0002": [Self.task(saved.tasks[0].id)]], remembering: snapshot)

        let refreshed = try await harness.refreshed()

        #expect(refreshed.tasks.map(\.id) == [saved.tasks[0].id, ticked.id])
        #expect(refreshed.tasks.map(\.isCompleted) == [false, true])
        // The next day, forgotten.
        harness.wait(16 * 60 * 60)
        #expect(try await harness.refreshed(Harness.tomorrow).tasks.map(\.id) == [saved.tasks[0].id])
    }

    @Test("After a quit, a task unticked on the phone meanwhile is open; a snapshot of My Day teaches nothing")
    func rememberedButUnticked() async throws {
        let saved = TodaySnapshot(
            day: Harness.today,
            tasks: [sampleTask("fake-id-0100", completed: true), sampleTask("fake-id-0102", completed: true)],
            lists: [], source: .dueDate, fetchedAt: Harness.start.addingTimeInterval(-60)
        )
        // The phone unticked fake-id-0100: Graph has it open.
        let unticked = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100")]], remembering: saved)
        let snapshot = try await unticked.refreshed()
        #expect(snapshot.tasks.map(\.id) == ["fake-id-0100", "fake-id-0102"])
        #expect(snapshot.tasks.map(\.isCompleted) == [false, true])

        let fromMyDay = Harness(tasks: [:], remembering: saved.labelled(.myDay))
        #expect(try await fromMyDay.refreshed().tasks.isEmpty)
    }

    // MARK: Failures

    @Test("A list that fails, or the lists, fail the refresh: there is no part to keep")
    func failures() async throws {
        let failingList = Harness(tasks: ["fake-id-0002": [Self.task("fake-id-0100")]])
        failingList.graph.change { $0.failingLists = ["fake-id-0002": 403] }
        await #expect(throws: APIError.status(403)) { try await failingList.refreshed() }

        let failingLists = Harness(tasks: [:])
        failingLists.graph.change { $0.listsStatus = 503 }
        await #expect(throws: APIError.status(503)) { try await failingLists.refreshed() }
    }
}
