import Foundation

/// The undocumented To Do endpoint that holds My Day (PLAN.md §1.2, decision 2).
///
/// Step 3.3 reads the My Day feed; step 4.3 adds the one write, `CommittedDay`
/// (with `CommittedOrder` when adding). Those two calls are the whole
/// undocumented surface (`CLAUDE.md`). The type
/// is internal, like everything in this folder: only `SubstrateMyDayService`
/// (step 3.4) uses it, and no other module can (§4.2).
///
/// Requests go through `AuthorizedClient` with `.substrate`: a token minted
/// for `outlook.office.com`, sent to `substrate.office.com` only (S1, S2).
/// There is no `x-anchormailbox` header: the phone shows a write at once
/// without it, so the app never handles the account's CID (S8, decision 28).
struct SubstrateAPI: Sendable {
    /// The force unwrap is on fixed text that is a valid URL.
    static let baseURL = URL(string: "https://substrate.office.com/todob2/api/v1")!

    private let client: AuthorizedClient

    init(client: AuthorizedClient) {
        self.client = client
    }

    /// The tasks of My Day on `day`, completed ones included, in the order
    /// the feed gives them (S5).
    ///
    /// `day` is always sent. Without it the server takes the UTC day, which
    /// is the wrong one between midnight and 01:00 or 02:00 in Paris (S5,
    /// E11). Give the local day: `LocalDay(date:calendar:)`.
    ///
    /// M0 saw one page only. If an answer ever carries a next-page link, it
    /// is followed; `AuthorizedClient` checks the link's host before the token
    /// goes there (§4.7).
    ///
    /// - Throws: `APIError.invalidResponse` when an answer is not a feed the
    ///   app can read, which includes a task without its ID, list or title
    ///   (step 3.1); `APIError.status` for a status other than 2xx, with
    ///   Microsoft's error code; whatever `AuthorizedClient` throws.
    func myDayFeed(day: LocalDay) async throws -> [TodoTask] {
        let firstPage = Self.baseURL
            .appending(path: "myDayFeed/sections/tasks")
            .appending(queryItems: [URLQueryItem(name: "date", value: day.isoString)])
        var tasks: [TodoTask] = []
        var next: URL? = firstPage
        while let url = next {
            let page: SubstrateCollection<SubstrateTask> = try await get(url)
            tasks += page.items.map { TodoTask(substrate: $0, feedDay: day) }
            next = page.nextLink
        }
        return tasks
    }

    /// Puts the task `taskID` of the list `listID` into My Day on `day`, or
    /// takes it out with `day: nil`: `PATCH /taskfolders/{listId}/tasks/{taskId}`
    /// (S7).
    ///
    /// Adding sends `CommittedDay` as the calendar day (`2026-11-15`, which
    /// the server stores as UTC midnight), `PostponedDay: null` as M0 did,
    /// and `CommittedOrder` when `order` is given: My Day lists larger
    /// values first (S4), so a value above every other puts the task at the
    /// top (decision 27). M0 wrote the day and the order in two calls (E5);
    /// here they go in one. Removing sends `CommittedDay: null` only (E6).
    ///
    /// Setting values rather than flipping them makes the request safe to
    /// send again. The answer, the whole task, is not read: the refresh
    /// that follows reads My Day as the server has it.
    ///
    /// - Throws: `APIError.status` with Microsoft's code for a status other
    ///   than 2xx (404: the task no longer exists); whatever
    ///   `AuthorizedClient` throws.
    func setCommittedDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws {
        let url = Self.baseURL
            .appending(path: "taskfolders")
            .appending(idSegment: listID)
            .appending(path: "tasks")
            .appending(idSegment: taskID)
        let body = try JSONEncoder().encode(CommittedDayChange(day: day, order: order))
        _ = try await client.send(
            HTTPRequest(
                method: .patch,
                url: url,
                headers: ["Content-Type": "application/json", "Accept": "application/json"],
                body: body
            ),
            to: .substrate
        )
    }

    // MARK: Requests

    private func get<Value: Decodable>(_ url: URL) async throws -> Value {
        let response = try await client.send(
            HTTPRequest(method: .get, url: url, headers: ["Accept": "application/json"]),
            to: .substrate
        )
        do {
            return try JSONDecoder().decode(Value.self, from: response.body)
        } catch {
            // A shape the app cannot read is structural, whatever the detail:
            // three in a row switch to the fallback (§4.4).
            throw APIError.invalidResponse
        }
    }
}
