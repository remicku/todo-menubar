import Foundation
import Testing
// `@testable` reaches `AccessCheck.summary(of:)`, which is internal.
@testable import TodoCore

@MainActor
@Suite("Access check")
struct AccessCheckTests {
    /// A check whose Graph and token endpoint are one fake, answered in
    /// order: the Graph token, the lists, then the Substrate token.
    func check(_ answers: [HTTPResponse]) -> (FakeHTTPClient, AccessCheck) {
        let http = FakeHTTPClient(answers: answers)
        let client = OAuthClient(configuration: OAuthClientTests.configuration, http: http)
        let tokens = AccessTokenProvider(client: client, store: TestTokenStore())
        return (http, AccessCheck(graph: GraphAPI(client: AuthorizedClient(http: http, tokens: tokens)), tokens: tokens))
    }

    @Test("Both tokens work: the lists are counted, and a Substrate token is minted")
    func bothWork() async throws {
        let (http, check) = check([try tokenAnswer(), try fixtureResponse("graph_lists"), try tokenAnswer()])

        await check.run()

        #expect(check.listCount == 35)
        #expect(check.substrateTokenWorks == true)
        let tokenRequests = await http.requests.filter { $0.method == .post }
        let scopes = try tokenRequests.map { try formFields(body(of: $0))["scope"] }
        #expect(scopes == [
            "https://graph.microsoft.com/Tasks.ReadWrite offline_access",
            "https://outlook.office.com/Tasks.ReadWrite offline_access",
        ])
    }

    @Test("The lists read are kept for the settings, in Graph's order, the built-in ones known by their kind")
    func lists() async throws {
        let (_, check) = check([try tokenAnswer(), try fixtureResponse("graph_lists"), try tokenAnswer()])

        await check.run()

        let lists = try #require(check.lists)
        #expect(lists.count == 35)
        #expect(lists.first == TaskList(id: "fake-id-0001", name: "Tâches", wellKnown: .defaultList))
        #expect(lists.last?.wellKnown == .flaggedEmails)
        #expect(lists.dropFirst().dropLast().allSatisfy { $0.wellKnown == nil })
    }

    @Test("Each check fails on its own")
    func eachOnItsOwn() async throws {
        let graphDown = check([try tokenAnswer(), .text(503, ""), try tokenAnswer()]).1
        await graphDown.run()
        #expect(graphDown.listCount == nil)
        #expect(graphDown.substrateTokenWorks == true)

        let substrateRefused = check([
            try tokenAnswer(), try fixtureResponse("graph_lists"), try .json(400, ["error": "invalid_grant"]),
        ]).1
        await substrateRefused.run()
        #expect(substrateRefused.listCount == 35)
        #expect(substrateRefused.substrateTokenWorks == false)
    }

    @Test("A new run forgets the last result first")
    func rerun() async throws {
        let (_, check) = check([try tokenAnswer(), try fixtureResponse("graph_lists"), try tokenAnswer()])
        await check.run()
        #expect(check.listCount == 35)

        await check.run()  // no answer left: offline

        #expect(check.listCount == nil)
        #expect(check.lists == nil)
        // The Substrate token minted by the first run is still valid.
        #expect(check.substrateTokenWorks == true)
    }

    @Test("The log shows a network error by its code, never with its URL")
    func summary() throws {
        let url = try #require(URL(string: "https://graph.microsoft.com/v1.0/me/todo/lists/fake-id-0001/tasks"))
        let error = URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLErrorKey: url])
        #expect(AccessCheck.summary(of: error) == "URLError -1009")
        #expect(AccessCheck.summary(of: OAuthError.reauthenticationRequired) == "reauthenticationRequired")
        #expect(AccessCheck.summary(of: APIError.status(503)) == "status(503, retryAfter: nil, code: nil)")
        // Microsoft's error code is an identifier, not the message (S9).
        #expect(
            AccessCheck.summary(of: APIError.status(429, code: "activityLimitReached"))
                == #"status(429, retryAfter: nil, code: Optional("activityLimitReached"))"#
        )
    }
}
