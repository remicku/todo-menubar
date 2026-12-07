import Foundation
import Testing
import TodoCore

@Suite("Graph API")
struct GraphAPITests {
    /// A `GraphAPI` and the token provider it asks, both answered by one
    /// fake: the provider's refresh comes first, then Graph's pages.
    struct Harness {
        let http: FakeHTTPClient
        let graph: GraphAPI

        init(_ answers: [HTTPResponse], store: TestTokenStore = TestTokenStore()) {
            http = FakeHTTPClient(answers: answers)
            let client = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let tokens = AccessTokenProvider(client: client, store: store)
            graph = GraphAPI(client: AuthorizedClient(http: http, tokens: tokens))
        }

        /// The requests sent to Graph, without the token endpoint's.
        func graphRequests() async -> [HTTPRequest] {
            await http.requests.filter { $0.url.host() == "graph.microsoft.com" }
        }
    }

    @Test("The lists of the fixture decode, the built-in ones with Microsoft's names")
    func lists() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("graph_lists")])

        let lists = try await harness.graph.lists()

        #expect(lists.count == 35)
        #expect(lists.first == GraphTaskList(id: "fake-id-0001", displayName: "Tâches", wellknownListName: "defaultList"))
        #expect(lists.last?.wellknownListName == "flaggedEmails")
        #expect(lists.last?.displayName == "Flagged Emails")
    }

    @Test("The request is a GET of /me/todo/lists with the Graph token")
    func request() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("graph_lists")])
        _ = try await harness.graph.lists()

        let request = try #require(await harness.graphRequests().first)
        #expect(request.method == .get)
        #expect(request.url.absoluteString == "https://graph.microsoft.com/v1.0/me/todo/lists")
        #expect(request.headers["Authorization"] == "Bearer fake-access-token")
        #expect(request.headers["Accept"] == "application/json")
        // The token was minted for Graph.
        let tokenRequest = try #require(await harness.http.requests.first)
        #expect(try formFields(body(of: tokenRequest))["scope"] == "https://graph.microsoft.com/Tasks.ReadWrite offline_access")
    }

    @Test("Pages are followed to the last one, each with the token")
    func paging() async throws {
        let next = "https://graph.microsoft.com/v1.0/me/todo/lists?$skip=2"
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["value": [list(1), list(2)], "@odata.nextLink": next]),
            try .json(200, ["value": [list(3)]]),
        ])

        let lists = try await harness.graph.lists()

        #expect(lists.map(\.id) == ["fake-id-0001", "fake-id-0002", "fake-id-0003"])
        let requests = await harness.graphRequests()
        #expect(requests.map(\.url.absoluteString) == ["https://graph.microsoft.com/v1.0/me/todo/lists", next])
        #expect(requests.allSatisfy { $0.headers["Authorization"] == "Bearer fake-access-token" })
        // One token for both pages.
        #expect(await harness.http.requests.count == 3)
    }

    @Test("A next-page link to another host is not followed, so the token does not go there", arguments: [
        "https://graph.example.com/v1.0/me/todo/lists?$skip=2",
        "http://graph.microsoft.com/v1.0/me/todo/lists?$skip=2",
        "https://graph.microsoft.com.example.com/v1.0/me/todo/lists?$skip=2",
    ])
    func untrustedNextLink(next: String) async throws {
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["value": [list(1)], "@odata.nextLink": next]),
        ])

        await #expect(throws: APIError.untrustedHost(URL(string: next)?.host())) {
            try await harness.graph.lists()
        }
        #expect(await harness.graphRequests().count == 1)
    }

    @Test("An error status and an unreadable answer are reported", arguments: [
        (HTTPResponse.text(503, "Service Unavailable"), APIError.status(503)),
        (.text(200, "not JSON"), .invalidResponse),
        (.text(200, #"{"items":[]}"#), .invalidResponse),
    ])
    func failures(answer: HTTPResponse, expected: APIError) async throws {
        let harness = Harness([try tokenAnswer(), answer])
        await #expect(throws: expected) { try await harness.graph.lists() }
    }

    @Test("Signed out, nothing is sent")
    func signedOut() async {
        let harness = Harness([], store: TestTokenStore(refreshToken: nil))
        await #expect(throws: OAuthError.notSignedIn) { try await harness.graph.lists() }
        #expect(await harness.http.requests.isEmpty)
    }

    // MARK: Open tasks due in a window

    @Test("Open tasks: the list's ID percent-encoded in the path, and the filter M0 checked")
    func openTasksRequest() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["value": []])])

        // Real IDs end with `=` (G17).
        let tasks = try await harness.graph.openTasks(
            listID: "fake-id-0001==",
            dueFrom: try instant("2026-11-14T12:00:00Z"),
            dueTo: try instant("2026-11-15T11:59:59Z")
        )

        #expect(tasks.isEmpty)
        let request = try #require(await harness.graphRequests().first)
        #expect(request.method == .get)
        #expect(request.url.host() == "graph.microsoft.com")
        #expect(request.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks")
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query == [URLQueryItem(
            name: "$filter",
            value: "status ne 'completed' and dueDateTime/dateTime ge '2026-11-14T12:00:00Z'"
                + " and dueDateTime/dateTime le '2026-11-15T11:59:59Z'"
        )])
        #expect(request.headers["Authorization"] == "Bearer fake-access-token")
    }

    @Test("Open tasks: every page is read, and each task belongs to the list asked for")
    func openTasksPages() async throws {
        // A page of M0 with its next-page link (`spike/README.md`).
        let next = try #require(fixtureJSON("graph_tasks")["@odata.nextLink"] as? String)
        let harness = Harness([try tokenAnswer(), try fixtureResponse("graph_tasks"), try .json(200, ["value": []])])

        let tasks = try await harness.graph.openTasks(
            listID: "fake-id-0001",
            dueFrom: try instant("2000-01-01T00:00:00Z"),
            dueTo: try instant("2026-11-15T11:59:59Z")
        )

        // Graph filters; the client returns what it got, completed ones included.
        #expect(tasks.count == 20)
        #expect(tasks.allSatisfy { $0.listID == "fake-id-0001" && !$0.isInMyDay })
        #expect(await harness.graphRequests().map(\.url.absoluteString).last == next)
    }

    // MARK: Tick and untick

    @Test("A tick is a PATCH of the task's status, both IDs percent-encoded", arguments: [
        (true, "completed"),
        (false, "notStarted"),
    ])
    func setCompleted(isCompleted: Bool, status: String) async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["id": "fake-id-0036==", "status": status])])

        try await harness.graph.setCompleted(isCompleted, taskID: "fake-id-0036==", listID: "fake-id-0001==")

        let request = try #require(await harness.graphRequests().first)
        #expect(request.method == .patch)
        #expect(request.url.host() == "graph.microsoft.com")
        #expect(request.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks/fake-id-0036%3D%3D")
        #expect(request.url.query() == nil)
        #expect(request.headers["Authorization"] == "Bearer fake-access-token")
        #expect(request.headers["Content-Type"] == "application/json")
        // The status, and nothing else: no completed date (decision 33).
        let body = try JSONSerialization.jsonObject(with: try #require(request.body)) as? [String: String]
        #expect(body == ["status": status])
    }

    @Test("A task deleted elsewhere answers 404, with Microsoft's code")
    func setCompletedDeleted() async throws {
        let harness = Harness([
            try tokenAnswer(),
            try .json(404, ["error": ["code": "ErrorItemNotFound", "message": "The specified object was not found in the store."]]),
        ])

        await #expect(throws: APIError.status(404, code: "ErrorItemNotFound")) {
            try await harness.graph.setCompleted(true, taskID: "fake-id-0036", listID: "fake-id-0001")
        }
        #expect(RetryPolicy.classify(APIError.status(404, code: "ErrorItemNotFound")) == .structural)
        // Sent once: a 404 is not retried.
        #expect(await harness.graphRequests().count == 1)
    }

    // MARK: Due date

    @Test("A due date is a PATCH of dueDateTime: noon of the day in UTC, the same day whichever way Graph reads it")
    func setDueDay() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["id": "fake-id-0036=="])])

        try await harness.graph.setDueDay(try day(2026, 11, 15), taskID: "fake-id-0036==", listID: "fake-id-0001==")

        let request = try #require(await harness.graphRequests().first)
        #expect(request.method == .patch)
        #expect(request.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks/fake-id-0036%3D%3D")
        #expect(request.headers["Authorization"] == "Bearer fake-access-token")
        #expect(request.headers["Content-Type"] == "application/json")
        // The due date, and nothing else. Not the start of the day in UTC,
        // `2026-11-14T23:00:00` for Paris: Graph kept its date, the day
        // before (G18).
        let body = try JSONSerialization.jsonObject(with: try #require(request.body)) as? [String: [String: String]]
        #expect(body == ["dueDateTime": ["dateTime": "2026-11-15T12:00:00", "timeZone": "UTC"]])
        // The date as written, and the date of that instant from UTC−11 to
        // UTC+11, are all November 15.
        let noon = try instant("2026-11-15T12:00:00Z")
        for hours in [-11, 0, 11] {
            let zone = try #require(TimeZone(secondsFromGMT: hours * 3600))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            #expect(LocalDay(date: noon, calendar: calendar) == (try day(2026, 11, 15)), "UTC\(hours)")
        }
    }

    // MARK: Create

    @Test("A create is a POST of the title into the list, the list's ID percent-encoded")
    func createTask() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("graph_task_created").withStatus(201)])

        let task = try await harness.graph.createTask(title: "Task 1", listID: "fake-id-0001==")

        // The answer of M0's create (E5), read as Graph wrote it.
        #expect(task.id == "fake-id-0045")
        #expect(task.listID == "fake-id-0001==")
        #expect(task.title == "Task 1")
        #expect(!task.isCompleted && !task.isInMyDay)
        let request = try #require(await harness.graphRequests().first)
        #expect(request.method == .post)
        #expect(request.url.host() == "graph.microsoft.com")
        #expect(request.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks")
        #expect(request.headers["Authorization"] == "Bearer fake-access-token")
        #expect(request.headers["Content-Type"] == "application/json")
        // The title, and nothing else.
        let body = try JSONSerialization.jsonObject(with: try #require(request.body)) as? [String: String]
        #expect(body == ["title": "Task 1"])
    }

    @Test("A create whose answer has no ID is unreadable")
    func createTaskUnreadable() async throws {
        let harness = Harness([try tokenAnswer(), try .json(201, ["title": "Task 1"])])
        await #expect(throws: APIError.invalidResponse) {
            try await harness.graph.createTask(title: "Task 1", listID: "fake-id-0001")
        }
    }

    @Test("As the engine's writer, a create goes into the default list, read from the lists first")
    func createInDefaultList() async throws {
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["value": [
                ["id": "fake-id-0002", "displayName": "List 2", "wellknownListName": "none"],
                ["id": "fake-id-0001==", "displayName": "Tâches", "wellknownListName": "defaultList"],
            ]]),
            try fixtureResponse("graph_task_created").withStatus(201),
        ])
        let writer: any TaskWriter = harness.graph

        let address = try await writer.createTask(title: "Task 1", inList: nil)

        #expect(address == TaskAddress(taskID: "fake-id-0045", listID: "fake-id-0001=="))
        let requests = await harness.graphRequests()
        #expect(requests.map(\.method) == [.get, .post])
        #expect(requests.last?.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks")
    }

    /// The lists of an account with the default list, a list of its own and
    /// the flagged emails, as Graph returns them.
    static func threeLists() throws -> HTTPResponse {
        try .json(200, ["value": [
            ["id": "fake-id-0002", "displayName": "List 2", "wellknownListName": "none"],
            ["id": "fake-id-0001==", "displayName": "Tâches", "wellknownListName": "defaultList"],
            ["id": "fake-id-0035", "displayName": "Flagged Emails", "wellknownListName": "flaggedEmails"],
        ]])
    }

    @Test("A create goes into the list chosen in the settings while the account has it, read from the lists first")
    func createInChosenList() async throws {
        let harness = Harness([try tokenAnswer(), try Self.threeLists(), try fixtureResponse("graph_task_created").withStatus(201)])
        let writer: any TaskWriter = harness.graph

        let address = try await writer.createTask(title: "Task 1", inList: "fake-id-0002")

        #expect(address == TaskAddress(taskID: "fake-id-0045", listID: "fake-id-0002"))
        let requests = await harness.graphRequests()
        #expect(requests.map(\.method) == [.get, .post])
        #expect(requests.last?.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0002/tasks")
    }

    @Test("A chosen list the account no longer has, or the flagged emails, gives way to the default list", arguments: [
        "fake-id-0099",
        "fake-id-0035",
    ])
    func createInMissingList(chosen: String) async throws {
        let harness = Harness([try tokenAnswer(), try Self.threeLists(), try fixtureResponse("graph_task_created").withStatus(201)])
        let writer: any TaskWriter = harness.graph

        let address = try await writer.createTask(title: "Task 1", inList: chosen)

        #expect(address.listID == "fake-id-0001==")
        #expect(await harness.graphRequests().last?.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks")
    }

    @Test("A created task is looked for in the list its create used")
    func findTaskInChosenList() async throws {
        let harness = Harness([
            try tokenAnswer(),
            try Self.threeLists(),
            try .json(200, ["value": [
                ["id": "fake-id-0053", "title": "Task 9", "status": "notStarted", "createdDateTime": "2026-11-15T08:00:00.5Z"],
            ]]),
        ])
        let writer: any TaskWriter = harness.graph

        let found = try await writer.findTask(title: "Task 9", createdSince: try instant("2026-11-15T08:00:00Z"), inList: "fake-id-0002")

        #expect(found == TaskAddress(taskID: "fake-id-0053", listID: "fake-id-0002"))
        #expect(await harness.graphRequests().last?.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0002/tasks")
    }

    // MARK: Looking for a created task (step 4.4)

    @Test("Looking for a created task reads every open task of the default list, page after page, and takes the one with that title made since")
    func findTask() async throws {
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["value": [
                ["id": "fake-id-0002", "displayName": "List 2", "wellknownListName": "none"],
                ["id": "fake-id-0001==", "displayName": "Tâches", "wellknownListName": "defaultList"],
            ]]),
            // A page of M0 with its next-page link: five older tasks.
            try fixtureResponse("graph_tasks_open"),
            try .json(200, ["value": [
                // Made before, or with another title, or with no date.
                ["id": "fake-id-0050", "title": "Task 9", "status": "notStarted", "createdDateTime": "2026-11-15T07:59:59.9999999Z"],
                ["id": "fake-id-0051", "title": "Task 10", "status": "notStarted", "createdDateTime": "2026-11-15T08:00:30Z"],
                ["id": "fake-id-0052", "title": "Task 9", "status": "notStarted"],
                ["id": "fake-id-0053", "title": "Task 9", "status": "notStarted", "createdDateTime": "2026-11-15T08:00:00.5Z"],
            ]]),
        ])
        let writer: any TaskWriter = harness.graph

        let found = try await writer.findTask(title: "Task 9", createdSince: try instant("2026-11-15T08:00:00Z"), inList: nil)

        #expect(found == TaskAddress(taskID: "fake-id-0053", listID: "fake-id-0001=="))
        let requests = await harness.graphRequests()
        #expect(requests.map(\.method) == [.get, .get, .get])
        let first = requests[1]
        #expect(first.url.path(percentEncoded: true) == "/v1.0/me/todo/lists/fake-id-0001%3D%3D/tasks")
        let query = URLComponents(url: first.url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query == [URLQueryItem(name: "$filter", value: "status ne 'completed'")])
    }

    @Test("No open task with that title made since: none found", arguments: ["Task 3", "Task 99"])
    func findTaskNone(title: String) async throws {
        let harness = Harness([
            try tokenAnswer(),
            try fixtureResponse("graph_lists"),
            // "Task 3" is there, made in September 2026.
            try fixtureResponse("graph_tasks_open"),
            try .json(200, ["value": []]),
        ])
        let writer: any TaskWriter = harness.graph

        let found = try await writer.findTask(title: title, createdSince: try instant("2026-11-15T08:00:00Z"), inList: nil)

        #expect(found == nil)
        // The same task is found from an earlier date.
        if title == "Task 3" {
            let again = Harness([
                try tokenAnswer(),
                try fixtureResponse("graph_lists"),
                try fixtureResponse("graph_tasks_open"),
                try .json(200, ["value": []]),
            ])
            let earlier: any TaskWriter = again.graph
            #expect(try await earlier.findTask(title: title, createdSince: try instant("2026-09-17T17:43:25Z"), inList: nil) != nil)
        }
    }

    @Test("Without a default list, nothing is looked for")
    func findTaskWithoutDefaultList() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["value": [list(2)]])])
        let writer: any TaskWriter = harness.graph

        await #expect(throws: APIError.invalidResponse) {
            try await writer.findTask(title: "Task 9", createdSince: .now, inList: nil)
        }
        #expect(await harness.graphRequests().map(\.method) == [.get])
    }

    @Test("Without a default list, nothing is created")
    func createWithoutDefaultList() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["value": [list(2)]])])
        let writer: any TaskWriter = harness.graph

        await #expect(throws: APIError.invalidResponse) { try await writer.createTask(title: "Task 1", inList: nil) }
        #expect(await harness.graphRequests().map(\.method) == [.get])
    }
}

// MARK: - Helpers

extension HTTPResponse {
    /// The same answer with another status: a fixture saved with 200 that
    /// Graph sends with 201.
    func withStatus(_ status: Int) -> HTTPResponse {
        HTTPResponse(status: status, headers: headers, body: body)
    }
}

/// A list as Graph writes it, for pages built in a test.
private func list(_ number: Int) -> [String: Any] {
    let id = "fake-id-" + String(repeating: "0", count: 4 - String(number).count) + String(number)
    return ["id": id, "displayName": "List \(number)", "wellknownListName": "none"]
}

/// A 200 answer whose body is a fixture of `Fixtures/`.
func fixtureResponse(_ name: String) throws -> HTTPResponse {
    HTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: try fixtureData(name))
}

/// A fixture of `Fixtures/`: a sanitized response saved by the M0 spike
/// (`spike/README.md` describes each one).
func fixtureData(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}
