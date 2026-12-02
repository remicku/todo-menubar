import Foundation
import Testing
import TodoCore

@Suite("Authorized client")
struct AuthorizedClientTests {
    /// The client and the token provider it asks, both answered by one fake,
    /// in order: token requests and API requests mixed, as they are sent.
    struct Harness {
        static let now = Date(timeIntervalSince1970: 1_800_000_000)  // Fri, 15 Jan 2027 08:00:00 GMT

        let http: FakeHTTPClient
        let client: AuthorizedClient

        init(_ answers: [HTTPResponse], store: TestTokenStore = TestTokenStore()) {
            http = FakeHTTPClient(answers: answers)
            let oauth = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
            let tokens = AccessTokenProvider(client: oauth, store: store)
            client = AuthorizedClient(http: http, tokens: tokens, now: { Harness.now })
        }

        /// The requests sent to an API, without the token endpoint's.
        func apiRequests() async -> [HTTPRequest] {
            await http.requests.filter { $0.url.host() != "login.microsoftonline.com" }
        }

        /// The scope of each token request, in order.
        func tokenScopes() async throws -> [String?] {
            try await http.requests
                .filter { $0.url.host() == "login.microsoftonline.com" }
                .map { try formFields(body(of: $0))["scope"] }
        }
    }

    // The force unwraps are on fixed text that is a valid URL.
    static let graphURL = URL(string: "https://graph.microsoft.com/v1.0/me/todo/lists")!
    static let feedURL = URL(string: "https://substrate.office.com/todob2/api/v1/myDayFeed/sections/tasks?date=2027-01-15")!

    // MARK: The token

    @Test("Each API gets its own token, and the request keeps its headers", arguments: [
        (APIResource.graph, "https://graph.microsoft.com/v1.0/me/todo/lists", "https://graph.microsoft.com/Tasks.ReadWrite offline_access"),
        (.substrate, "https://substrate.office.com/todob2/api/v1/myDayFeed/sections/tasks?date=2027-01-15", "https://outlook.office.com/Tasks.ReadWrite offline_access"),
    ])
    func bearer(resource: APIResource, link: String, scope: String) async throws {
        let url = try #require(URL(string: link))
        let answer = try HTTPResponse.json(200, ["value": []])
        let harness = Harness([try tokenAnswer(accessToken: "fake-access-token-1"), answer])

        let response = try await harness.client.send(
            HTTPRequest(method: .get, url: url, headers: ["Accept": "application/json"]),
            to: resource
        )

        #expect(response == answer)
        #expect(try await harness.tokenScopes() == [scope])
        let request = try #require(await harness.apiRequests().first)
        #expect(request.url == url)
        #expect(request.headers == ["Accept": "application/json", "Authorization": "Bearer fake-access-token-1"])
    }

    @Test("Any 2xx is a success", arguments: [200, 201, 204])
    func success(status: Int) async throws {
        let harness = Harness([try tokenAnswer(), HTTPResponse(status: status)])
        let response = try await harness.client.send(HTTPRequest(method: .get, url: Self.graphURL), to: .graph)
        #expect(response.status == status)
    }

    @Test("Signed out, nothing is sent")
    func signedOut() async {
        let harness = Harness([], store: TestTokenStore(refreshToken: nil))
        await #expect(throws: OAuthError.notSignedIn) {
            try await harness.client.send(HTTPRequest(method: .get, url: Self.graphURL), to: .graph)
        }
        #expect(await harness.http.requests.isEmpty)
    }

    // MARK: Hosts

    @Test("A token goes nowhere but HTTPS on its API's host: not even asked for", arguments: [
        (APIResource.graph, "https://graph.example.com/v1.0/me/todo/lists"),
        (.graph, "http://graph.microsoft.com/v1.0/me/todo/lists"),
        (.graph, "https://graph.microsoft.com.example.com/v1.0/me/todo/lists"),
        (.graph, "https://graph.microsoft.com:8443/v1.0/me/todo/lists"),
        (.graph, "https://substrate.office.com/todob2/api/v1/tasks"),  // the other API's host
        (.substrate, "https://graph.microsoft.com/v1.0/me/todo/lists"),
        // The token's audience, but not the host the app calls (S1).
        (.substrate, "https://outlook.office.com/todob2/api/v1/tasks"),
        // A next-page link of Substrate (`NextLink`) to another host.
        (.substrate, "https://substrate.example.com/todob2/api/v1/myDayFeed/sections/tasks?$skip=50"),
    ])
    func untrustedHost(resource: APIResource, link: String) async throws {
        let url = try #require(URL(string: link))
        let harness = Harness([try tokenAnswer(), try .json(200, [:])])

        await #expect(throws: APIError.untrustedHost(url.host())) {
            try await harness.client.send(HTTPRequest(method: .get, url: url), to: resource)
        }
        #expect(await harness.http.requests.isEmpty)
    }

    @Test("Scheme and host are compared without case, and the default port is the same host", arguments: [
        "HTTPS://Graph.Microsoft.COM/v1.0/me/todo/lists",
        "https://graph.microsoft.com:443/v1.0/me/todo/lists",
    ])
    func sameHost(link: String) async throws {
        let harness = Harness([try tokenAnswer(), try .json(200, [:])])
        let url = try #require(URL(string: link))
        _ = try await harness.client.send(HTTPRequest(method: .get, url: url), to: .graph)
        #expect(await harness.apiRequests().map { $0.url } == [url])
    }

    // MARK: 401

    @Test("A 401 then a 200 succeeds, with one refresh and the same request sent again")
    func unauthorizedOnce() async throws {
        let harness = Harness([
            try tokenAnswer(accessToken: "fake-access-token-1"),
            .text(401, ""),
            try tokenAnswer(accessToken: "fake-access-token-2"),
            try .json(200, ["id": "fake-id-0001"]),
        ])
        let body = Data(#"{"status":"completed"}"#.utf8)
        let request = HTTPRequest(method: .patch, url: Self.graphURL, headers: ["Content-Type": "application/json"], body: body)

        let response = try await harness.client.send(request, to: .graph)

        #expect(response.status == 200)
        #expect(try await harness.tokenScopes().count == 2)
        let sent = await harness.apiRequests()
        #expect(sent.map { $0.headers["Authorization"] } == ["Bearer fake-access-token-1", "Bearer fake-access-token-2"])
        #expect(sent.allSatisfy { $0.method == .patch && $0.url == Self.graphURL && $0.body == body })
    }

    @Test("A second 401 is reported, and asks for a sign-in")
    func unauthorizedTwice() async throws {
        let harness = Harness([try tokenAnswer(), .text(401, ""), try tokenAnswer(), .text(401, "")])

        let error = await #expect(throws: APIError.status(401)) {
            try await harness.client.send(HTTPRequest(method: .get, url: Self.graphURL), to: .graph)
        }

        #expect(error.map { RetryPolicy.classify($0) } == .auth)
        #expect(await harness.apiRequests().count == 2)
        #expect(await harness.http.requests.count == 4)
    }

    @Test("When no new token comes, the request is not sent again")
    func refreshRefused() async throws {
        let harness = Harness([try tokenAnswer(), .text(401, ""), try .json(400, ["error": "invalid_grant"])])

        await #expect(throws: OAuthError.reauthenticationRequired) {
            try await harness.client.send(HTTPRequest(method: .get, url: Self.feedURL), to: .substrate)
        }
        #expect(await harness.apiRequests().count == 1)
    }

    // MARK: Other statuses

    @Test("Other error statuses are reported at once, never sent again", arguments: [400, 403, 404, 410, 429, 500, 503])
    func errorStatus(status: Int) async throws {
        let harness = Harness([try tokenAnswer(), .text(status, "")])

        await #expect(throws: APIError.status(status, retryAfter: nil)) {
            try await harness.client.send(HTTPRequest(method: .get, url: Self.graphURL), to: .graph)
        }
        #expect(await harness.http.requests.count == 2)
    }

    @Test("Retry-After is read on 429 and 503, in seconds or as a date, whatever the case of its name", arguments: [
        (429, "Retry-After", "5", Duration.seconds(5)),
        (503, "Retry-After", "5", .seconds(5)),
        (429, "retry-after", "5", .seconds(5)),  // HTTP/2 writes every name in lower case
        (503, "Retry-After", "Fri, 15 Jan 2027 08:00:30 GMT", .seconds(30)),
        (429, "Retry-After", "3600", .seconds(60)),
        (429, "Retry-After", "soon", nil),
        (500, "Retry-After", "5", nil),  // only 429 and 503
    ])
    func retryAfter(status: Int, header: String, value: String, expected: Duration?) async throws {
        let harness = Harness([try tokenAnswer(), HTTPResponse(status: status, headers: [header: value])])

        await #expect(throws: APIError.status(status, retryAfter: expected)) {
            try await harness.client.send(HTTPRequest(method: .get, url: Self.graphURL), to: .graph)
        }
    }

    // MARK: Error bodies

    @Test("Microsoft's error code comes with the status, for both APIs; another body gives none", arguments: [
        // Graph's throttling of a batch, seen in M0 (G15). The message is made up.
        (APIResource.graph, 429, #"{"error":{"code":"activityLimitReached","message":"Too many requests."}}"#, "activityLimitReached" as String?),
        // The two shapes Substrate sent in M0 (S9).
        (.substrate, 400, #"{"error":{"code":"invalidRequest","message":"Endpoint not supported: v1/myDayFeed"}}"#, "invalidRequest"),
        (
            .substrate, 500,
            #"{"error":{"code":"generalException","message":"Internal Server Error","innerError":{"code":"ErrorInternalServerError","message":"An internal server error occurred. The operation failed."}}}"#,
            "generalException"
        ),
        (.graph, 400, #"{"error":{"message":"No code."}}"#, nil),
        // The token endpoint's shape (A9), not the APIs'.
        (.graph, 400, #"{"error":"invalid_request"}"#, nil),
        (.substrate, 503, "Service Unavailable", nil),
        (.substrate, 404, "", nil),
    ])
    func errorCode(resource: APIResource, status: Int, body: String, code: String?) async throws {
        let url = resource == .graph ? Self.graphURL : Self.feedURL
        let harness = Harness([try tokenAnswer(), .text(status, body)])

        await #expect(throws: APIError.status(status, code: code)) {
            try await harness.client.send(HTTPRequest(method: .get, url: url), to: resource)
        }
    }
}
