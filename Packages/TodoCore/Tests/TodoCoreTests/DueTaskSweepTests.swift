import Foundation
import Testing
@testable import TodoCore

@Suite("Due-today sweep")
struct DueTaskSweepTests {
    /// A sweep over `count` lists, each with one task, answered by a fake Graph.
    struct Harness {
        let lists: [TaskList]
        let http: FakeHTTPClient
        let tokens: AccessTokenProvider
        let sweep: DueTaskSweep

        init(lists count: Int, failing: [String: Int] = [:]) {
            // fake-id-0201, fake-id-0202…
            let lists = (0..<count).map { index in
                TaskList(id: "fake-id-0\(201 + index)", name: "List \(index + 1)", wellKnown: nil)
            }
            self.lists = lists
            let graph = FakeGraph(
                lists: [],
                tasks: Dictionary(uniqueKeysWithValues: lists.map { ($0.id, [FakeGraph.TaskEntry(id: "task-of-\($0.id)")]) })
            )
            graph.change { $0.failingLists = failing }
            http = FakeHTTPClient(responder: { try graph.answer($0) })
            tokens = AccessTokenProvider(
                client: OAuthClient(configuration: OAuthClientTests.configuration, http: http),
                store: TestTokenStore()
            )
            sweep = DueTaskSweep(graph: GraphAPI(client: AuthorizedClient(http: http, tokens: tokens)))
        }

        /// Mints the Graph token now, so that every request from then on is the sweep's.
        func mintToken() async throws {
            _ = try await tokens.token(for: .graph)
        }

        /// Sweeps every list for the tasks due on November 15, 2026.
        func run() async throws -> [TodoTask] {
            let window = DueTaskSweep.window(dueOn: try day(2026, 11, 15))
            return try await sweep.tasks(in: lists, dueFrom: window.from, dueTo: window.to, includingCompleted: true)
        }
    }

    // MARK: The window

    @Test("The window of a day runs from the day before at noon UTC to the day at 11:59:59 UTC")
    func window() throws {
        let window = DueTaskSweep.window(dueOn: try day(2026, 11, 15))
        #expect(window.from == (try instant("2026-11-14T12:00:00Z")))
        #expect(window.to == (try instant("2026-11-15T11:59:59Z")))
    }

    @Test("A Graph due date is in the window exactly when decision 31 reads it as that day", arguments: [
        "2026-11-14T11:59:59", // November 14 in UTC+12
        "2026-11-14T12:00:00", // midnight in UTC+12 (Fiji)
        "2026-11-14T23:00:00", // midnight in Paris, winter time
        "2026-11-15T00:00:00", // midnight in UTC
        "2026-11-15T11:00:00", // midnight in UTC−11 (Pago Pago)
        "2026-11-15T11:59:59",
        "2026-11-15T12:00:00", // November 16 in UTC+12
    ])
    func windowFollowsDecision31(dateTime: String) throws {
        let today = try day(2026, 11, 15)
        let due = DateTimeTimeZone(text: dateTime + ".0000000", timeZone: "UTC")
        let instant = try #require(due.date)
        let window = DueTaskSweep.window(dueOn: today)

        #expect((window.from...window.to).contains(instant) == (due.dayOfMidnight == today))
    }

    // MARK: Two at a time

    @Test("Two requests at a time: the next list is asked only when one comes back")
    func twoAtATime() async throws {
        let harness = Harness(lists: 5)
        try await harness.mintToken()
        let before = await harness.http.requests.count
        await harness.http.hold()

        let sweep = Task { try await harness.run() }
        for asked in 2...5 {
            await harness.http.waitForRequests(before + asked)
            await letOtherTasksRun()
            // No third request while two are out.
            #expect(await harness.http.requests.count == before + asked)
            #expect(await harness.http.heldCount == 2)
            await harness.http.releaseOne()
        }
        await harness.http.release()
        let tasks = try await sweep.value

        #expect(tasks.map(\.id) == harness.lists.map { "task-of-\($0.id)" })
        #expect(tasks.map(\.listID) == harness.lists.map(\.id))
        #expect(await harness.http.requests.compactMap(\.sweptListID).sorted() == harness.lists.map(\.id))
    }

    @Test("Answers that come back out of order still give the lists in order")
    func listOrder() async throws {
        let harness = Harness(lists: 4)
        try await harness.mintToken()
        let before = await harness.http.requests.count
        await harness.http.hold()

        let sweep = Task { try await harness.run() }
        for asked in 2...4 {
            await harness.http.waitForRequests(before + asked)
            await letOtherTasksRun()
            // The request that came last answers first.
            await harness.http.releaseOne(newest: true)
        }
        await harness.http.release()

        #expect(try await sweep.value.map(\.listID) == harness.lists.map(\.id))
    }

    @Test("An error on one list fails the sweep, and no other list is asked")
    func failure() async throws {
        let harness = Harness(lists: 5, failing: ["fake-id-0201": 503, "fake-id-0202": 503])
        try await harness.mintToken()
        let before = await harness.http.requests.count
        await harness.http.hold()

        let sweep = Task { try await harness.run() }
        await harness.http.waitForRequests(before + 2)
        // One of the first two lists fails: the sweep asks no other list.
        await harness.http.releaseOne()
        await letOtherTasksRun()
        #expect(await harness.http.requests.count == before + 2)

        await harness.http.release()
        await #expect(throws: APIError.status(503)) { try await sweep.value }
        #expect(await harness.http.requests.count == before + 2)
    }

    @Test("No list, no request")
    func noList() async throws {
        let harness = Harness(lists: 0)
        #expect(try await harness.run().isEmpty)
        #expect(await harness.http.requests.isEmpty)
    }
}
