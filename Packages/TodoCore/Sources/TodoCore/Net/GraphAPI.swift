import Foundation

/// The official Microsoft Graph v1.0 API, for To Do (PLAN.md §1.1, §4.2).
///
/// Step 2.5 reads the lists, to prove that the Graph token works. Tasks come
/// in step 3.4, writes in M4. The bearer token, the host check and the retry
/// after a 401 belong to `AuthorizedClient` (step 3.2).
public struct GraphAPI: Sendable {
    /// The force unwrap is on fixed text that is a valid URL.
    static let baseURL = URL(string: "https://graph.microsoft.com/v1.0")!

    private let client: AuthorizedClient

    public init(client: AuthorizedClient) {
        self.client = client
    }

    /// Every To Do list of the account, all pages read.
    public func lists() async throws -> [GraphTaskList] {
        try await collection(at: Self.baseURL.appending(path: "me/todo/lists"))
    }

    // MARK: Requests

    /// Reads a collection page after page, following `@odata.nextLink`. A
    /// link comes from the response: `AuthorizedClient` checks its host
    /// before the token goes there (§4.7).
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
        let response = try await client.send(
            HTTPRequest(method: .get, url: url, headers: ["Accept": "application/json"]),
            to: .graph
        )
        do {
            return try JSONDecoder().decode(Value.self, from: response.body)
        } catch {
            throw APIError.invalidResponse
        }
    }
}
