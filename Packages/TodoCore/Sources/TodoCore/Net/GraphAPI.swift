import Foundation

/// The official Microsoft Graph v1.0 API, for To Do (PLAN.md §1.1, §4.2).
///
/// Step 2.5 reads the lists, to prove that the Graph token works. Tasks come
/// in step 3.4, writes in M4. Step 3.2 moves the bearer token and the host
/// check into `AuthorizedClient`, with the retry after a 401.
public struct GraphAPI: Sendable {
    /// The force unwrap is on fixed text that is a valid URL.
    static let baseURL = URL(string: "https://graph.microsoft.com/v1.0")!

    private let http: any HTTPClient
    private let tokens: AccessTokenProvider

    public init(http: any HTTPClient, tokens: AccessTokenProvider) {
        self.http = http
        self.tokens = tokens
    }

    /// Every To Do list of the account, all pages read.
    public func lists() async throws -> [GraphTaskList] {
        try await collection(at: Self.baseURL.appending(path: "me/todo/lists"))
    }

    // MARK: Requests

    /// Reads a collection page after page, following `@odata.nextLink`.
    private func collection<Item: Decodable>(at firstPage: URL) async throws -> [Item] {
        var items: [Item] = []
        var next: URL? = firstPage
        while let url = next {
            let page: GraphPage<Item> = try await get(url)
            items += page.value
            next = page.nextLink
        }
        return items
    }

    private func get<Value: Decodable>(_ url: URL) async throws -> Value {
        // A next-page link comes from the response, and the request carries
        // the bearer token: it goes to Graph's own host or nowhere (§4.7).
        guard url.scheme == "https", url.host() == Self.baseURL.host() else {
            throw GraphError.untrustedHost(url.host())
        }
        let token = try await tokens.token(for: .graph)
        let response = try await http.send(HTTPRequest(
            method: .get,
            url: url,
            headers: ["Authorization": "Bearer \(token.value)", "Accept": "application/json"]
        ))
        guard (200..<300).contains(response.status) else {
            throw GraphError.status(response.status)
        }
        do {
            return try JSONDecoder().decode(Value.self, from: response.body)
        } catch {
            throw GraphError.invalidResponse
        }
    }
}

/// Why a Graph request failed. A failure of the network itself is not here:
/// it comes through as a `URLError`. Step 3.2 sorts these into transient,
/// structural and sign-in errors.
public enum GraphError: Error, Equatable, Sendable {
    /// Graph answered with this HTTP error status.
    case status(Int)
    /// The answer is not the JSON the app expects.
    case invalidResponse
    /// A link pointed to a host other than `graph.microsoft.com`: the
    /// request was not sent. Only the host is kept: the rest of a link holds
    /// IDs.
    case untrustedHost(String?)
}
