import Foundation
import Testing
@testable import TodoCore

@Suite("Substrate API")
struct SubstrateAPITests {
    /// A `SubstrateAPI` and the token provider it asks, both answered by one
    /// fake: the provider's refresh comes first, then the feed's pages.
    struct Harness {
        let http: FakeHTTPClient
        let substrate: SubstrateAPI

        init(_ answers: [HTTPResponse], store: TestTokenStore = TestTokenStore()) {
            http = FakeHTTPClient(answers: answers)
            let client = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let tokens = AccessTokenProvider(client: client, store: store)
            substrate = SubstrateAPI(client: AuthorizedClient(http: http, tokens: tokens))
        }

        /// The requests sent to Substrate, without the token endpoint's.
        func feedRequests() async -> [HTTPRequest] {
            await http.requests.filter { $0.url.host() == "substrate.office.com" }
        }
    }

    static let feedURL = "https://substrate.office.com/todob2/api/v1/myDayFeed/sections/tasks?date=2026-11-15"

    // MARK: The request

    @Test("The feed is asked for the local day, written out, with the Substrate token and no anchor header")
    func request() async throws {
        // 00:30 on November 15 in Paris is still November 14 in UTC, the day
        // the server would take without `date` (S5).
        let today = LocalDay(date: try instant("2026-11-14T23:30:00Z"), calendar: try calendar("Europe/Paris"))
        let harness = Harness([try tokenAnswer(), try fixtureResponse("myday_feed")])

        _ = try await harness.substrate.myDayFeed(day: today)

        let request = try #require(await harness.feedRequests().first)
        #expect(request.method == .get)
        #expect(request.url.absoluteString == Self.feedURL)
        // These two headers and nothing else: no `x-anchormailbox` (decision 28).
        #expect(request.headers == ["Accept": "application/json", "Authorization": "Bearer fake-access-token"])
        // The token was minted for Outlook's audience (S2).
        let tokenRequest = try #require(await harness.http.requests.first)
        #expect(try formFields(body(of: tokenRequest))["scope"] == "https://outlook.office.com/Tasks.ReadWrite offline_access")
        #expect(await harness.http.requests.count == 2)
    }

    // MARK: Answers

    @Test("The feed fixture gives its seven tasks, in order, all in My Day of the day asked for")
    func feed() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("myday_feed")])

        let tasks = try await harness.substrate.myDayFeed(day: day(2026, 11, 15))

        // The same mapping as step 3.1's tests, read from the same answer.
        #expect(tasks == (try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))))
        #expect(tasks.map(\.id) == [
            "fake-id-0036", "fake-id-0039", "fake-id-0041", "fake-id-0042", "fake-id-0043", "fake-id-0044", "fake-id-0045",
        ])
        #expect(tasks.allSatisfy { $0.isInMyDay })
        #expect(tasks.filter(\.isCompleted).map(\.id) == ["fake-id-0045"])
    }

    @Test("The feed with a recurring task due on a date decodes")
    func dueAndRecurring() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("myday_feed_due_recurring")])

        let tasks = try await harness.substrate.myDayFeed(day: day(2026, 11, 14))

        #expect(tasks.count == 1)
        #expect(tasks.first?.dueDay == (try day(2023, 6, 25)))
        #expect(tasks.first?.isRecurring == true)
        #expect(tasks.first?.isInMyDay == true)
    }

    @Test("An empty feed is an empty array, not an error")
    func emptyFeed() async throws {
        let harness = Harness([try tokenAnswer(), try fixtureResponse("myday_feed_empty")])

        let tasks = try await harness.substrate.myDayFeed(day: day(2026, 11, 15))

        #expect(tasks.isEmpty)
        #expect(await harness.feedRequests().count == 1)
    }

    // MARK: Pages

    @Test("A next-page link is followed, whatever its name's spelling", arguments: [
        "@odata.nextLink", "NextLink", "nextLink", "@odata.NEXTLINK",
    ])
    func paging(key: String) async throws {
        // M0 saw no paging (S5): the fixture's tasks are cut in two pages here.
        let items = try #require(fixtureJSON("myday_feed")["Value"] as? [[String: Any]])
        let next = Self.feedURL + "&$skip=4"
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["Value": Array(items[..<4]), key: next]),
            try .json(200, ["Value": Array(items[4...]), key: NSNull()]),
        ])

        let tasks = try await harness.substrate.myDayFeed(day: day(2026, 11, 15))

        #expect(tasks == (try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))))
        let requests = await harness.feedRequests()
        #expect(requests.map(\.url.absoluteString) == [Self.feedURL, next])
        #expect(requests.allSatisfy { $0.headers["Authorization"] == "Bearer fake-access-token" })
        // One token for both pages.
        #expect(await harness.http.requests.count == 3)
    }

    @Test("A next-page link anywhere else than HTTPS on Substrate's host is not followed", arguments: [
        "https://substrate.example.com/todob2/api/v1/myDayFeed/sections/tasks?$skip=4",
        "http://substrate.office.com/todob2/api/v1/myDayFeed/sections/tasks?$skip=4",
        // The token's audience, but not the host the app calls (S1).
        "https://outlook.office.com/todob2/api/v1/myDayFeed/sections/tasks?$skip=4",
        "https://graph.microsoft.com/v1.0/me/todo/lists",
        // A relative link has no host to check: refused too.
        "myDayFeed/sections/tasks?$skip=4",
    ])
    func untrustedNextLink(next: String) async throws {
        let items = try #require(fixtureJSON("myday_feed")["Value"] as? [[String: Any]])
        let harness = Harness([
            try tokenAnswer(),
            try .json(200, ["Value": items, "@odata.nextLink": next]),
        ])

        await #expect(throws: APIError.untrustedHost(URL(string: next)?.host())) {
            try await harness.substrate.myDayFeed(day: day(2026, 11, 15))
        }
        #expect(await harness.feedRequests().count == 1)
    }

    // MARK: Failures

    @Test("An error answer is reported with Microsoft's code, as M0 saw them (S9)", arguments: [
        (400, #"{"error":{"code":"invalidRequest","message":"Endpoint not supported: v1/myDayFeed"}}"#, "invalidRequest"),
        (
            500,
            #"{"error":{"code":"generalException","message":"Internal Server Error","innerError":{"code":"ErrorInternalServerError","message":"An internal server error occurred. The operation failed."}}}"#,
            "generalException"
        ),
    ])
    func errorAnswer(status: Int, body: String, code: String) async throws {
        let harness = Harness([try tokenAnswer(), .text(status, body)])

        await #expect(throws: APIError.status(status, code: code)) {
            try await harness.substrate.myDayFeed(day: day(2026, 11, 15))
        }
        // Each request is sent once: when to try again is the sync engine's call.
        #expect(await harness.feedRequests().count == 1)
    }

    @Test("An answer the app cannot read is reported, and counts toward the fallback", arguments: [
        "not JSON",
        #"{"items":[]}"#,
        // A task without its ID: the whole answer is unreadable (step 3.1).
        #"{"Value":[{"ParentFolderId":"fake-id-0001","Subject":"Task 1"}]}"#,
    ])
    func unreadable(body: String) async throws {
        let harness = Harness([try tokenAnswer(), .text(200, body)])

        let error = await #expect(throws: APIError.invalidResponse) {
            try await harness.substrate.myDayFeed(day: day(2026, 11, 15))
        }
        #expect(error.map { RetryPolicy.classify($0) } == .structural)
    }

    @Test("Signed out, nothing is sent")
    func signedOut() async {
        let harness = Harness([], store: TestTokenStore(refreshToken: nil))
        await #expect(throws: OAuthError.notSignedIn) {
            try await harness.substrate.myDayFeed(day: day(2026, 11, 15))
        }
        #expect(await harness.http.requests.isEmpty)
    }

    // MARK: The write: CommittedDay

    @Test("Adding to My Day is one PATCH of the day, a null PostponedDay and the order, both IDs percent-encoded")
    func addToMyDay() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["Id": "fake-id-0045=="])])

        try await harness.substrate.setCommittedDay(
            try day(2026, 11, 15),
            order: try instant("2026-11-15T05:09:24Z"),
            taskID: "fake-id-0045==",
            listID: "fake-id-0001=="
        )

        let request = try #require(await harness.feedRequests().first)
        #expect(request.method == .patch)
        #expect(request.url.host() == "substrate.office.com")
        #expect(request.url.path(percentEncoded: true) == "/todob2/api/v1/taskfolders/fake-id-0001%3D%3D/tasks/fake-id-0045%3D%3D")
        #expect(request.url.query() == nil)
        // No `x-anchormailbox` (decision 28).
        #expect(request.headers == [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Authorization": "Bearer fake-access-token",
        ])
        // The shapes M0 sent (E5): the calendar day, an explicit null, the
        // order as UTC to the second.
        let fields = try jsonFields(of: request)
        #expect(Set(fields.keys) == ["CommittedDay", "PostponedDay", "CommittedOrder"])
        #expect(fields["CommittedDay"] as? String == "2026-11-15")
        #expect(fields["PostponedDay"] is NSNull)
        #expect(fields["CommittedOrder"] as? String == "2026-11-15T05:09:24Z")
        // The token was minted for Outlook's audience (S2).
        let tokenRequest = try #require(await harness.http.requests.first)
        #expect(try formFields(body(of: tokenRequest))["scope"] == "https://outlook.office.com/Tasks.ReadWrite offline_access")
    }

    @Test("Removing from My Day sends a null CommittedDay, and nothing else")
    func removeFromMyDay() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["Id": "fake-id-0045"])])

        try await harness.substrate.setCommittedDay(nil, order: nil, taskID: "fake-id-0045", listID: "fake-id-0001")

        let request = try #require(await harness.feedRequests().first)
        let body = try jsonFields(of: request)
        #expect(Set(body.keys) == ["CommittedDay"])
        #expect(body["CommittedDay"] is NSNull)
    }

    @Test("Adding without an order sends the day only")
    func addWithoutOrder() async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, ["Id": "fake-id-0045"])])

        try await harness.substrate.setCommittedDay(try day(2026, 11, 15), order: nil, taskID: "fake-id-0045", listID: "fake-id-0001")

        let request = try #require(await harness.feedRequests().first)
        let body = try jsonFields(of: request)
        #expect(Set(body.keys) == ["CommittedDay", "PostponedDay"])
    }

    @Test("A task deleted elsewhere answers 404, with Microsoft's code, sent once")
    func setCommittedDayDeleted() async throws {
        let harness = Harness([
            try tokenAnswer(),
            .text(404, #"{"error":{"code":"ErrorItemNotFound","message":"The specified object was not found in the store."}}"#),
        ])

        await #expect(throws: APIError.status(404, code: "ErrorItemNotFound")) {
            try await harness.substrate.setCommittedDay(try day(2026, 11, 15), order: nil, taskID: "fake-id-0045", listID: "fake-id-0001")
        }
        #expect(await harness.feedRequests().count == 1)
    }

    // MARK: The service

    @Test("SubstrateMyDayService gives the feed of the day it is asked for")
    func service() async throws {
        let http = FakeHTTPClient(try tokenAnswer(), try fixtureResponse("myday_feed"))
        let tokens = AccessTokenProvider(
            client: OAuthClient(configuration: OAuthClientTests.configuration, http: http),
            store: TestTokenStore()
        )
        let service = SubstrateMyDayService(client: AuthorizedClient(http: http, tokens: tokens))

        let tasks = try await service.tasks(for: day(2026, 11, 15))

        #expect(tasks == (try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))))
        #expect(await http.requests.last?.url.absoluteString == Self.feedURL)
    }

    @Test("SubstrateMyDayService writes CommittedDay for setMyDay")
    func serviceWrite() async throws {
        let http = FakeHTTPClient(try tokenAnswer(), try .json(200, ["Id": "fake-id-0045"]))
        let tokens = AccessTokenProvider(
            client: OAuthClient(configuration: OAuthClientTests.configuration, http: http),
            store: TestTokenStore()
        )
        let service = SubstrateMyDayService(client: AuthorizedClient(http: http, tokens: tokens))

        try await service.setMyDay(try day(2026, 11, 15), order: nil, taskID: "fake-id-0045", listID: "fake-id-0001")

        let request = try #require(await http.requests.last)
        #expect(request.method == .patch)
        #expect(request.url.absoluteString == "https://substrate.office.com/todob2/api/v1/taskfolders/fake-id-0001/tasks/fake-id-0045")
    }
}

/// The JSON object sent as the body of `request`, its `null`s as `NSNull`.
private func jsonFields(of request: HTTPRequest) throws -> [String: Any] {
    let body = try #require(request.body)
    return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
}
