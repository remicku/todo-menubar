import Foundation
import Testing
@testable import TodoCore

@Suite("My Day feed provider")
struct MyDayFeedProviderTests {
    /// The provider, wired to fakes: My Day, Graph and its sign-in server, the clock.
    struct Harness {
        /// 08:00 UTC, 09:00 in Paris, on November 15, 2026.
        static let start = Date(timeIntervalSince1970: 1_794_729_600)
        /// The day of `myday_feed.json`. The force unwrap is on a valid date.
        static let today = LocalDay(year: 2026, month: 11, day: 15)!

        /// The default list, a list of the person's, and the flagged emails.
        static let lists = [
            GraphTaskList(id: "fake-id-0001", displayName: "Tâches", wellknownListName: "defaultList"),
            GraphTaskList(id: "fake-id-0018", displayName: "List Q", wellknownListName: "none"),
            GraphTaskList(id: "fake-id-0002", displayName: "List A", wellknownListName: "none"),
            GraphTaskList(id: "fake-id-0035", displayName: "Flagged Emails", wellknownListName: "flaggedEmails"),
        ]

        let myDay: FakeMyDayService
        let graph: FakeGraph
        let http: FakeHTTPClient
        let clock = TestClock(start)
        let provider: MyDayFeedProvider

        /// - Parameters:
        ///   - feed: My Day: the seven tasks of `myday_feed.json` unless the test gives its own.
        ///   - lists: what Graph has; `Harness.lists` unless the test gives its own.
        ///   - tasks: the tasks Graph returns for each list, due today or not.
        init(
            feed: [TodoTask]? = nil,
            lists: [GraphTaskList] = Harness.lists,
            tasks: [String: [FakeGraph.TaskEntry]] = [:],
            includesDueTasks: Bool = true
        ) throws {
            myDay = FakeMyDayService(feed: try feed ?? feedTasks(fixtureData("myday_feed"), day: Self.today))
            let graph = FakeGraph(lists: lists, tasks: tasks)
            self.graph = graph
            http = FakeHTTPClient(responder: { try graph.answer($0) })
            let oauth = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let api = AuthorizedClient(http: http, tokens: AccessTokenProvider(client: oauth, store: TestTokenStore()))
            let clock = clock
            provider = MyDayFeedProvider(
                myDay: myDay,
                graph: GraphAPI(client: api),
                includesDueTasks: includesDueTasks,
                now: { clock.now() }
            )
        }

        /// Every snapshot of one refresh, in order.
        func refresh(_ day: LocalDay = Harness.today, urgency: ReadUrgency = .routine) async throws -> [TodaySnapshot] {
            var snapshots: [TodaySnapshot] = []
            for try await snapshot in provider.snapshots(for: day, urgency: urgency) {
                snapshots.append(snapshot)
            }
            return snapshots
        }

        /// The last snapshot of one refresh, the fullest.
        func refreshed(_ day: LocalDay = Harness.today, urgency: ReadUrgency = .routine) async throws -> TodaySnapshot {
            try #require(try await refresh(day, urgency: urgency).last)
        }

        /// Moves the clock `seconds` forward.
        func wait(_ seconds: TimeInterval) {
            clock.set(clock.now().addingTimeInterval(seconds))
        }

        /// How many times the lists were read so far.
        func listReads() async -> Int {
            await http.requests.filter(\.readsLists).count
        }

        /// The lists asked for tasks due today so far, in the order asked.
        func sweptLists() async -> [String] {
            await http.requests.compactMap(\.sweptListID)
        }
    }

    /// The order of `myday_feed.json`, the order of the official apps (E3).
    static let fixtureOrder = [
        "fake-id-0036", "fake-id-0039", "fake-id-0041", "fake-id-0042", "fake-id-0043", "fake-id-0044", "fake-id-0045",
    ]

    // MARK: Order

    @Test("The feed comes out in the fixture's order, whatever order it came in")
    func fixtureOrder() async throws {
        let feed = try feedTasks(fixtureData("myday_feed"), day: Harness.today)
        let harness = try Harness(feed: Array(feed.reversed()))

        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.map(\.id) == Self.fixtureOrder)
        #expect(snapshot.day == Harness.today)
        #expect(snapshot.source == .myDay)
        #expect(snapshot.fetchedAt == Harness.start)
        #expect(await harness.myDay.days == [Harness.today])
    }

    @Test("Tasks due today go among the open tasks without order, oldest first")
    func dueTasksOldestFirst() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [
            // Created after the feed's task without order (2026-11-14T23:27:58Z).
            FakeGraph.TaskEntry(id: "fake-id-0101", createdDateTime: "2026-11-15T01:00:00Z"),
            // Created long before it.
            FakeGraph.TaskEntry(id: "fake-id-0100", createdDateTime: "2020-01-01T00:00:00Z"),
        ]])

        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.map(\.id) == [
            "fake-id-0036", "fake-id-0039", "fake-id-0041", "fake-id-0042", "fake-id-0043",
            "fake-id-0100", "fake-id-0044", "fake-id-0101",
            "fake-id-0045",
        ])
        let due = snapshot.tasks.filter { $0.listID == "fake-id-0002" }
        #expect(due.allSatisfy { !$0.isInMyDay && $0.dueDay == Harness.today && $0.myDayOrder == nil })
    }

    @Test("Completed tasks are kept, flagged, and last")
    func completedTasks() async throws {
        let harness = try Harness()

        let snapshot = try await harness.refreshed()

        #expect(snapshot.tasks.filter(\.isCompleted).map(\.id) == ["fake-id-0045"])
        #expect(snapshot.tasks.last?.id == "fake-id-0045")
        #expect(snapshot.tasks.dropLast().allSatisfy { !$0.isCompleted })
    }

    // MARK: Lists

    @Test("Each task's list is in the snapshot, and only those lists")
    func listNames() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])

        let snapshot = try await harness.refreshed()

        // The feed's two lists, and the list of the task due today.
        #expect(snapshot.lists.map(\.id) == ["fake-id-0001", "fake-id-0018", "fake-id-0002"])
        let first = try #require(snapshot.tasks.first)
        #expect(snapshot.list(of: first) == TaskList(id: "fake-id-0001", name: "Tâches", wellKnown: .defaultList))
        let due = try #require(snapshot.tasks.first { $0.id == "fake-id-0100" })
        #expect(snapshot.list(of: due)?.name == "List A")
    }

    @Test("A list the lists do not have causes one more read, not one per refresh")
    func unknownList() async throws {
        // List Q is missing from what Graph returns: shared with the account,
        // or deleted since.
        let harness = try Harness(lists: Harness.lists.filter { $0.id != "fake-id-0018" })

        let first = try await harness.refreshed()
        #expect(await harness.listReads() == 1)
        let taskInListQ = try #require(first.tasks.first { $0.listID == "fake-id-0018" })
        #expect(first.list(of: taskInListQ) == nil)

        // The read did not find it: the next refreshes do not ask again.
        _ = try await harness.refreshed()
        harness.wait(60 * 60)
        _ = try await harness.refreshed()
        #expect(await harness.listReads() == 1)

        // A task in a list made on the phone since the last read: one read.
        let newList = GraphTaskList(id: "fake-id-0099", displayName: "List New", wellknownListName: "none")
        harness.graph.change { $0.lists.append(newList) }
        let taskInNewList = TodoTask(
            id: "fake-id-0110", listID: "fake-id-0099", title: "Task 13", isCompleted: false, importance: .normal,
            dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: nil,
            myDayOrder: try instant("2026-11-15T06:00:00Z"), isRecurring: false, isInMyDay: true
        )
        await harness.myDay.setFeed(await harness.myDay.feed + [taskInNewList])

        let afterNewList = try await harness.refreshed()
        #expect(await harness.listReads() == 2)
        #expect(afterNewList.list(of: taskInNewList)?.name == "List New")

        _ = try await harness.refreshed()
        #expect(await harness.listReads() == 2)
    }

    @Test("Lists are read again after six hours, not before")
    func listsExpire() async throws {
        let harness = try Harness(includesDueTasks: false)

        _ = try await harness.refreshed()
        harness.wait(6 * 60 * 60 - 1)
        _ = try await harness.refreshed()
        #expect(await harness.listReads() == 1)

        harness.wait(1)
        _ = try await harness.refreshed()
        #expect(await harness.listReads() == 2)
    }

    @Test("Without the lists, the tasks still come, and the next refresh reads them again")
    func listsFail() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        harness.graph.change { $0.listsStatus = 503 }

        let snapshots = try await harness.refresh()

        // No lists, so nothing to sweep: one snapshot, My Day only, no names.
        #expect(snapshots.count == 1)
        #expect(snapshots.first?.tasks.map(\.id) == Self.fixtureOrder)
        #expect(snapshots.first?.lists.isEmpty == true)
        #expect(await harness.sweptLists().isEmpty)

        harness.graph.change { $0.listsStatus = 200 }
        let snapshot = try await harness.refreshed()
        #expect(await harness.listReads() == 2)
        #expect(snapshot.lists.count == 3)
        #expect(snapshot.tasks.contains { $0.id == "fake-id-0100" })
    }

    // MARK: Tasks due today

    @Test("A task due today is added once; one also in My Day is not added again")
    func dueTaskAddedOnce() async throws {
        let harness = try Harness(tasks: ["fake-id-0001": [
            // In the feed too: My Day's version stays, with its order.
            FakeGraph.TaskEntry(id: "fake-id-0041"),
            FakeGraph.TaskEntry(id: "fake-id-0100"),
        ]])

        // The first sweep: a first snapshot without it, then one with it.
        let first = try await harness.refresh()
        #expect(first.count == 2)
        #expect(first[0].tasks.map(\.id) == Self.fixtureOrder)
        try expectOnce(in: first[1])

        // A minute later, no sweep: the last result is kept.
        harness.wait(60)
        let kept = try await harness.refresh()
        #expect(kept.count == 1)
        try expectOnce(in: kept[0])

        // Five minutes after the sweep, a new one: once again.
        harness.wait(4 * 60)
        let again = try await harness.refresh()
        #expect(again.count == 2)
        for snapshot in again {
            try expectOnce(in: snapshot)
        }
        #expect(await harness.sweptLists().filter { $0 == "fake-id-0001" }.count == 2)
    }

    /// The seven tasks of the feed and `fake-id-0100`, each once; `fake-id-0041`
    /// as My Day has it.
    private func expectOnce(in snapshot: TodaySnapshot) throws {
        #expect(snapshot.tasks.count == 8)
        #expect(snapshot.tasks.filter { $0.id == "fake-id-0100" }.count == 1)
        let inBoth = snapshot.tasks.filter { $0.id == "fake-id-0041" }
        #expect(inBoth.count == 1)
        #expect(inBoth.first?.isInMyDay == true)
        #expect(inBoth.first?.myDayOrder != nil)
    }

    @Test("Tasks due on the day are added, open and completed, whatever Graph's filter let through")
    func dueDayChecked() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [
            FakeGraph.TaskEntry(id: "fake-id-0100"),
            // Midnight in Paris on November 16: due tomorrow.
            FakeGraph.TaskEntry(id: "fake-id-0101", dueDateTime: "2026-11-15T23:00:00.0000000"),
            // Midnight in Paris on November 14: due yesterday.
            FakeGraph.TaskEntry(id: "fake-id-0102", dueDateTime: "2026-11-13T23:00:00.0000000"),
            FakeGraph.TaskEntry(id: "fake-id-0103", status: "completed"),
        ]])

        let snapshot = try await harness.refreshed()

        // The completed one among the completed tasks, as the official apps
        // keep a task due today in My Day once ticked (S10).
        let due = snapshot.tasks.filter { $0.listID == "fake-id-0002" }
        #expect(due.map(\.id) == ["fake-id-0100", "fake-id-0103"])
        #expect(due.map(\.isCompleted) == [false, true])
        #expect(snapshot.tasks.last?.id == "fake-id-0103")
    }

    @Test("Every list but the flagged emails is swept once")
    func everyListButFlaggedEmails() async throws {
        let lists = try JSONDecoder().decode(GraphPage<GraphTaskList>.self, from: fixtureData("graph_lists")).value
        let harness = try Harness(lists: lists)

        _ = try await harness.refreshed()

        let swept = await harness.sweptLists()
        // Each once: 34 requests for 34 lists. Two run at once, so which of
        // the two reaches the network first is not set.
        #expect(swept.count == 34)
        #expect(Set(swept) == Set(lists.map(\.id)).subtracting(["fake-id-0035"]))
    }

    @Test("The sweep asks for the window of the day")
    func sweepWindow() async throws {
        let harness = try Harness()

        _ = try await harness.refreshed()

        let request = try #require(await harness.http.requests.first { $0.sweptListID == "fake-id-0001" })
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query == [URLQueryItem(
            name: "$filter",
            // Open and completed: no condition on the status.
            value: "dueDateTime/dateTime ge '2026-11-14T12:00:00Z'"
                + " and dueDateTime/dateTime le '2026-11-15T11:59:59Z'"
        )])
    }

    // MARK: When the sweep runs

    @Test("The feed does not wait for the sweep: the first snapshot comes while the sweep is out")
    func feedFirst() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()
        harness.wait(5 * 60)
        // Added to My Day on the phone since.
        let added = TodoTask(
            id: "fake-id-0110", listID: "fake-id-0001", title: "Task 13", isCompleted: false, importance: .normal,
            dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: nil,
            myDayOrder: try instant("2026-11-15T06:00:00Z"), isRecurring: false, isInMyDay: true
        )
        await harness.myDay.setFeed(await harness.myDay.feed + [added])
        // The token and the lists are still good: the requests from now on
        // are the sweep's, and they wait.
        let before = await harness.http.requests.count
        await harness.http.hold()

        // A sweep of the timer: the whole sweep only, two lists at a time.
        var snapshots = harness.provider.snapshots(for: Harness.today, urgency: .routine).makeAsyncIterator()
        let first = try await snapshots.next()

        // The new task is there at once, with the task due today kept from
        // the last sweep, while the new sweep's requests are held.
        #expect(first?.tasks.first?.id == "fake-id-0110")
        #expect(first?.tasks.contains { $0.id == "fake-id-0100" } == true)
        await harness.http.waitForRequests(before + 2)
        await letOtherTasksRun()
        #expect(await harness.http.heldCount == 2)

        await harness.http.release()
        let second = try await snapshots.next()
        #expect(second?.tasks.map(\.id) == first?.tasks.map(\.id))
        let end = try await snapshots.next()
        #expect(end == nil)
    }

    @Test("When the sweep runs again", arguments: [
        // Seconds after the last sweep, why the refresh reads, whether it sweeps.
        (299.0, ReadUrgency.routine, false),
        (300.0, .routine, true),
        // The panel opening, or the settings' Refresh, after a sweep that
        // worked: at once, however recent.
        (0.0, .now, true),
        (59.0, .now, true),
    ])
    func sweepTiming(after seconds: TimeInterval, urgency: ReadUrgency, sweeps: Bool) async throws {
        let harness = try Harness()
        _ = try await harness.refresh()
        let sweptBefore = await harness.sweptLists().count

        harness.wait(seconds)
        let snapshots = try await harness.refresh(urgency: urgency)

        #expect(snapshots.count == (sweeps ? 2 : 1))
        // The three lists that are not flagged emails.
        #expect(await harness.sweptLists().count == sweptBefore + (sweeps ? 3 : 0))
    }

    @Test("When someone is looking, the lists of the tasks due today shown are read first, then the whole sweep")
    func shownListsFirst() async throws {
        let harness = try Harness(tasks: [
            "fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")],
            "fake-id-0018": [],
        ])
        _ = try await harness.refresh()
        let sweptBefore = await harness.sweptLists().count

        // On the phone: the task due today ticked, and a task of another
        // list given today's date.
        harness.wait(10)
        harness.graph.change { state in
            state.tasks["fake-id-0002"]?[0].status = "completed"
            state.tasks["fake-id-0018"] = [FakeGraph.TaskEntry(id: "fake-id-0101")]
        }
        let snapshots = try await harness.refresh(urgency: .now)

        #expect(snapshots.count == 3)
        // As the last sweep left them; then its list read again: ticked;
        // then the whole sweep: the new task too.
        #expect(snapshots[0].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)
        #expect(snapshots[1].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        #expect(!snapshots[1].tasks.contains { $0.id == "fake-id-0101" })
        #expect(snapshots[2].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        #expect(snapshots[2].tasks.contains { $0.id == "fake-id-0101" })
        // One list first, then the three.
        let swept = await harness.sweptLists().dropFirst(sweptBefore)
        #expect(swept.first == "fake-id-0002")
        #expect(swept.count == 4)
    }

    @Test("The lists read first are kept when the whole sweep then fails, which still holds the next try a minute")
    func shownListsKept() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()
        harness.wait(10)
        harness.graph.change { state in
            state.tasks["fake-id-0002"]?[0].status = "completed"
            state.failingLists = ["fake-id-0018": 500]
        }

        let snapshots = try await harness.refresh(urgency: .now)

        #expect(snapshots.count == 2)
        #expect(snapshots[1].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        // The next refreshes keep what was read, without sweeping for a
        // minute after the failure.
        harness.wait(30)
        let next = try await harness.refresh(urgency: .now)
        #expect(next.count == 1)
        #expect(next[0].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        harness.graph.change { $0.failingLists = [:] }
        harness.wait(30)
        #expect(try await harness.refresh(urgency: .now).count == 3)
    }

    @Test("No task due today on screen but My Day's, or a sweep of the timer: the whole sweep only")
    func noShownListsFirst() async throws {
        // Nothing due today yet.
        let empty = try Harness()
        _ = try await empty.refresh()
        empty.wait(10)
        #expect(try await empty.refresh(urgency: .now).count == 2)
        #expect(await empty.sweptLists().count == 6)

        // Due today, but in My Day too: the feed reads it at each refresh.
        let inMyDay = try Harness(tasks: ["fake-id-0001": [FakeGraph.TaskEntry(id: "fake-id-0041")]])
        _ = try await inMyDay.refresh()
        inMyDay.wait(10)
        #expect(try await inMyDay.refresh(urgency: .now).count == 2)
        #expect(await inMyDay.sweptLists().count == 6)

        // A task due today shown, but nobody looking.
        let routine = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await routine.refresh()
        routine.wait(5 * 60)
        #expect(try await routine.refresh().count == 2)
        #expect(await routine.sweptLists().count == 6)
    }

    @Test("A failed read of the lists shown ends the sweep; the next try waits a minute")
    func shownListsFail() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()
        harness.wait(10)
        harness.graph.change { $0.failingLists = ["fake-id-0002": 429] }

        let failed = try await harness.refresh(urgency: .now)

        // The refresh works, with the task as the last sweep left it, and
        // no other list is asked.
        #expect(failed.count == 1)
        #expect(failed[0].tasks.contains { $0.id == "fake-id-0100" })
        #expect(await harness.sweptLists().count == 4)
        harness.graph.change { $0.failingLists = [:] }
        harness.wait(59)
        #expect(try await harness.refresh(urgency: .now).count == 1)
        harness.wait(1)
        #expect(try await harness.refresh(urgency: .now).count == 3)
    }

    @Test("A change made on the phone after a tick of the app wins in the lists read first")
    func shownListsAfterWrite() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()

        // Ticked in the panel, then unticked on the phone.
        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.wait(10)
        let snapshots = try await harness.refresh(urgency: .now)

        #expect(snapshots.count == 3)
        // The tick shows until the list is read again, then the phone's state.
        #expect(snapshots[0].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        #expect(snapshots[1].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)
        #expect(snapshots[2].tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)
    }

    @Test("A new day forgets the last sweep and sweeps at once")
    func newDay() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [
            FakeGraph.TaskEntry(id: "fake-id-0100"),
            // Due on November 16.
            FakeGraph.TaskEntry(id: "fake-id-0101", dueDateTime: "2026-11-15T23:00:00.0000000"),
        ]])
        #expect(try await harness.refreshed().tasks.contains { $0.id == "fake-id-0100" })

        // Thirty seconds later it is November 16 (in the test, at least).
        harness.wait(30)
        let tomorrow = Harness.today.advanced(by: 1)
        let snapshots = try await harness.refresh(tomorrow)

        #expect(snapshots.count == 2)
        #expect(!snapshots[0].tasks.contains { $0.listID == "fake-id-0002" })
        #expect(snapshots[1].tasks.filter { $0.listID == "fake-id-0002" }.map(\.id) == ["fake-id-0101"])
        #expect(snapshots.allSatisfy { $0.day == tomorrow })
        #expect(await harness.myDay.days == [Harness.today, tomorrow])
    }

    @Test("A failed sweep keeps the last result, and the next try waits a minute, even when the panel opens or the person asks")
    func failedSweep() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()

        harness.wait(5 * 60)
        harness.graph.change { $0.failingLists = ["fake-id-0018": 429] }
        let failed = try await harness.refresh()
        // The refresh itself succeeds, with the last result of the sweep.
        #expect(failed.count == 1)
        #expect(failed[0].tasks.contains { $0.id == "fake-id-0100" })

        harness.graph.change { $0.failingLists = [:] }
        harness.wait(59)
        // The server may have asked for that minute (`Retry-After`).
        #expect(try await harness.refresh(urgency: .now).count == 1)
        harness.wait(1)
        #expect(try await harness.refresh().count == 2)
    }

    @Test("A first sweep that fails leaves no task due today, and is tried again a minute later")
    func firstSweepFails() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        harness.graph.change { $0.failingLists = ["fake-id-0002": 500] }

        let failed = try await harness.refresh()
        #expect(failed.count == 1)
        #expect(failed[0].tasks.map(\.id) == Self.fixtureOrder)

        harness.graph.change { $0.failingLists = [:] }
        #expect(try await harness.refresh().count == 1)
        harness.wait(60)
        #expect(try await harness.refreshed().tasks.contains { $0.id == "fake-id-0100" })
    }

    @Test("With the setting off, no sweep; back on, a sweep at once; off again, the tasks leave")
    func setting() async throws {
        let harness = try Harness(
            tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]],
            includesDueTasks: false
        )

        let off = try await harness.refresh()
        #expect(off.count == 1)
        #expect(off[0].tasks.map(\.id) == Self.fixtureOrder)
        #expect(await harness.sweptLists().isEmpty)
        #expect(await harness.provider.includesDueTasks == false)

        await harness.provider.setIncludesDueTasks(true)
        let on = try await harness.refresh()
        #expect(on.count == 2)
        #expect(on[1].tasks.contains { $0.id == "fake-id-0100" })

        await harness.provider.setIncludesDueTasks(false)
        let offAgain = try await harness.refresh()
        #expect(offAgain.count == 1)
        #expect(offAgain[0].tasks.map(\.id) == Self.fixtureOrder)
    }

    // MARK: The app's writes

    @Test("A task due today ticked in the panel shows ticked at once, and stays so after the next sweep")
    func dueTaskTicked() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        #expect(try await harness.refreshed().tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)

        // The panel's tick reached Microsoft.
        harness.wait(10)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.graph.change { $0.tasks["fake-id-0002"]?[0].status = "completed" }

        // The refresh 1.5 s later does not sweep: the task due today comes
        // from the last sweep, ticked, among the completed ones.
        harness.wait(1.5)
        let refreshed = try await harness.refresh()
        #expect(refreshed.count == 1)
        let ticked = try #require(refreshed[0].tasks.first { $0.id == "fake-id-0100" })
        #expect(ticked.isCompleted)
        #expect(refreshed[0].tasks.last?.id == "fake-id-0100")

        // Unticked again: open again.
        await harness.provider.apply(.setCompleted(false), toTask: "fake-id-0100")
        harness.graph.change { $0.tasks["fake-id-0002"]?[0].status = "notStarted" }
        #expect(try await harness.refreshed().tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)

        // Ticked, then the next sweep: Graph has it completed, and it stays
        // among the completed ones (S10).
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        harness.graph.change { $0.tasks["fake-id-0002"]?[0].status = "completed" }
        harness.wait(5 * 60)
        let swept = try await harness.refreshed()
        #expect(swept.tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        #expect(swept.tasks.last?.id == "fake-id-0100")
    }

    @Test("A task due today deleted elsewhere leaves at once")
    func dueTaskDeleted() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()

        await harness.provider.apply(.deleted, toTask: "fake-id-0100")

        #expect(try await harness.refreshed().tasks.contains { $0.id == "fake-id-0100" } == false)
    }

    @Test("A tick confirmed while a sweep runs is applied over its result; the sweep after that decides")
    func tickDuringSweep() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()
        harness.wait(5 * 60)
        // The token and the lists are still good: the requests from now on
        // are the sweep's, and they wait.
        let before = await harness.http.requests.count
        await harness.http.hold()
        var snapshots = harness.provider.snapshots(for: Harness.today, urgency: .routine).makeAsyncIterator()
        _ = try await snapshots.next()
        await harness.http.waitForRequests(before + 2)

        // Graph still has the task open when the sweep reads its list.
        harness.wait(2)
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0100")
        await harness.http.release()

        let swept = try #require(try await snapshots.next())
        #expect(swept.tasks.first { $0.id == "fake-id-0100" }?.isCompleted == true)
        #expect(try await snapshots.next() == nil)

        // The phone unticks it; the next sweep, started after the tick, reads it so.
        harness.wait(5 * 60)
        #expect(try await harness.refreshed().tasks.first { $0.id == "fake-id-0100" }?.isCompleted == false)
    }

    @Test("A task of My Day is as the feed says: the write changes only the tasks kept from the sweep")
    func feedTaskTicked() async throws {
        let harness = try Harness()
        _ = try await harness.refresh()

        // Ticked in the panel, but the feed still has it open (it was
        // unticked on the phone since, say).
        await harness.provider.apply(.setCompleted(true), toTask: "fake-id-0036")

        #expect(try await harness.refreshed().tasks.first { $0.id == "fake-id-0036" }?.isCompleted == false)
    }

    @Test("With the setting off, writes are not kept")
    func writesWithSettingOff() async throws {
        let harness = try Harness(tasks: ["fake-id-0002": [FakeGraph.TaskEntry(id: "fake-id-0100")]])
        _ = try await harness.refresh()
        await harness.provider.setIncludesDueTasks(false)
        await harness.provider.apply(.deleted, toTask: "fake-id-0100")

        // Back on, the sweep at once brings the task, whatever was said.
        await harness.provider.setIncludesDueTasks(true)
        #expect(try await harness.refreshed().tasks.contains { $0.id == "fake-id-0100" })
    }

    // MARK: Failures

    @Test("When the feed fails, the refresh fails with its error, and Graph is not asked")
    func feedFails() async throws {
        let harness = try Harness()
        await harness.myDay.setFailure(APIError.status(400, code: "invalidRequest"))

        await #expect(throws: APIError.status(400, code: "invalidRequest")) {
            try await harness.refresh()
        }
        #expect(await harness.http.requests.isEmpty)
    }
}

@Suite("Order of today's tasks")
struct TodayOrderTests {
    @Test("Ordered tasks first, larger order first; then the others, oldest first; completed ones last, as they came")
    func order() throws {
        let tasks = try [
            task("done-ordered", order: "2026-11-15T09:00:00Z", completed: true),
            task("old", created: "2020-01-01T00:00:00Z"),
            task("low", order: "2026-11-15T01:00:00Z"),
            task("done-first", completed: true),
            task("new", created: "2026-11-15T00:00:00Z"),
            task("high", order: "2026-11-15T05:00:00Z"),
        ]

        #expect(MyDayFeedProvider.ordered(tasks).map(\.id) == ["high", "low", "old", "new", "done-ordered", "done-first"])
    }

    @Test("A task with no creation date comes after the dated ones, and equal keys keep their order")
    func ties() throws {
        let tasks = try [
            task("undated-1"),
            task("same-order-1", order: "2026-11-15T05:00:00Z"),
            task("dated", created: "2026-11-15T00:00:00Z"),
            task("same-created-1", created: "2020-01-01T00:00:00Z"),
            task("undated-2"),
            task("same-order-2", order: "2026-11-15T05:00:00Z"),
            task("same-created-2", created: "2020-01-01T00:00:00Z"),
        ]

        #expect(MyDayFeedProvider.ordered(tasks).map(\.id) == [
            "same-order-1", "same-order-2", "same-created-1", "same-created-2", "dated", "undated-1", "undated-2",
        ])
    }

    @Test("No task, no order")
    func empty() {
        #expect(MyDayFeedProvider.ordered([]).isEmpty)
    }

    /// A task with only what the order reads.
    private func task(_ id: String, order: String? = nil, created: String? = nil, completed: Bool = false) throws -> TodoTask {
        TodoTask(
            id: id, listID: "fake-id-0001", title: id, isCompleted: completed, importance: .normal,
            dueDay: nil, reminderDate: nil, isReminderOn: false, createdAt: try created.map(instant),
            myDayOrder: try order.map(instant), isRecurring: false, isInMyDay: order != nil
        )
    }
}
