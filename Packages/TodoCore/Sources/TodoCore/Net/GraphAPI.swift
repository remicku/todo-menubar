import Foundation
import os

/// The official Microsoft Graph v1.0 API, for To Do (PLAN.md §1.1, §4.2).
///
/// It reads the lists (step 2.5) and the open tasks due in a window (step
/// 3.4), ticks and unticks a task (step 4.2), creates one (step 4.3) in the
/// list the settings choose (step 6.3), reads every open task of a list
/// (step 4.4), and sets a due date (step 6.2).
/// The bearer token, the host check and the retry after a 401 belong to
/// `AuthorizedClient` (step 3.2).
public struct GraphAPI: Sendable {
    /// The force unwrap is on fixed text that is a valid URL.
    static let baseURL = URL(string: "https://graph.microsoft.com/v1.0")!

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// no title, no list name and no ID.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "GraphAPI"
    )

    private let client: AuthorizedClient

    public init(client: AuthorizedClient) {
        self.client = client
    }

    /// Every To Do list of the account, all pages read.
    public func lists() async throws -> [GraphTaskList] {
        try await collection(at: Self.baseURL.appending(path: "me/todo/lists"))
    }

    /// The ID of the list a new task goes to (§4.6, step 6.3): `chosen`, the
    /// list picked in the settings, while the account still has it;
    /// otherwise the built-in "Tasks" list, Graph's `defaultList` (G5).
    /// Read from the lists at each call.
    ///
    /// A list deleted on another device, or one of another account, thus
    /// gives way to the default list instead of failing every add: the task
    /// is never lost. The flagged emails, which the settings do not offer,
    /// give way too.
    ///
    /// - Parameter chosen: `nil` for the default list.
    /// - Throws: `APIError.invalidResponse` when the default list is needed
    ///   and no list is the default one, which To Do never allows: an
    ///   answer the app cannot use.
    public func newTaskListID(chosen: String?) async throws -> String {
        let lists = try await lists()
        if let chosen {
            if lists.contains(where: { $0.id == chosen && $0.wellknownListName != "flaggedEmails" }) {
                return chosen
            }
            Self.logger.notice("the list chosen for new tasks is gone: the default list instead")
        }
        guard let list = lists.first(where: { $0.wellknownListName == "defaultList" }) else {
            throw APIError.invalidResponse
        }
        return list.id
    }

    /// The open tasks of the list `listID` whose due date falls between
    /// `dueFrom` and `dueTo`, both included, all pages read (PLAN.md §4.4).
    ///
    /// Graph has no query across lists (G4): the due-today sweep asks each
    /// list in turn (`DueTaskSweep`). The filter is the one M0 checked (G10,
    /// G11). Its lower bound matters even when any early date would do:
    /// without it, Graph also returns the tasks that have no due date.
    ///
    /// - Parameters:
    ///   - dueFrom: the earliest `dueDateTime` wanted. Graph writes a due date
    ///     as local midnight converted to UTC (G12), so the window of a day is
    ///     not that day's UTC midnights: see `DueTaskSweep.window(dueOn:)`.
    ///   - dueTo: the latest `dueDateTime` wanted.
    public func openTasks(listID: String, dueFrom: Date, dueTo: Date) async throws -> [TodoTask] {
        try await tasks(listID: listID, filter: "status ne 'completed' and " + Self.dueFilter(from: dueFrom, to: dueTo))
    }

    /// The tasks of the list `listID`, open and completed, whose due date
    /// falls between `dueFrom` and `dueTo`, both included, all pages read.
    ///
    /// The due-today sweep of My Day asks this: the official apps keep a
    /// task due today among My Day's completed tasks once it is ticked
    /// (S10). The filter on the due date alone is one M0 checked (G11); its
    /// lower bound keeps out the tasks without a due date.
    public func tasks(listID: String, dueFrom: Date, dueTo: Date) async throws -> [TodoTask] {
        try await tasks(listID: listID, filter: Self.dueFilter(from: dueFrom, to: dueTo))
    }

    /// Every open task of the list `listID`, all pages read: the filter on
    /// the status alone, which M0 checked (G10, `graph_tasks_open.json`).
    ///
    /// The sync engine reads the default list this way when a create may
    /// have reached Graph without an answer, to find the task before it
    /// creates another (§4.6). A list can hold many open tasks; that case is
    /// rare.
    public func openTasks(listID: String) async throws -> [TodoTask] {
        try await tasks(listID: listID, filter: "status ne 'completed'")
    }

    /// The tasks of the list `listID` that `filter` keeps, all pages read.
    private func tasks(listID: String, filter: String) async throws -> [TodoTask] {
        let url = Self.baseURL
            .appending(path: "me/todo/lists")
            .appending(idSegment: listID)
            .appending(path: "tasks")
            .appending(queryItems: [URLQueryItem(name: "$filter", value: filter)])
        let tasks: [GraphTask] = try await collection(at: url)
        // Graph's tasks do not name their list: the request does.
        return tasks.map { TodoTask(graph: $0, listID: listID) }
    }

    /// The due dates from `from` to `to`, both included, as M0 wrote the
    /// filter (G11).
    private static func dueFilter(from: Date, to: Date) -> String {
        "dueDateTime/dateTime ge '\(filterText(from))' and dueDateTime/dateTime le '\(filterText(to))'"
    }

    /// Ticks or unticks the task `taskID` of the list `listID`:
    /// `PATCH /me/todo/lists/{listId}/tasks/{taskId}` with
    /// `{"status": "completed"}`, or `"notStarted"` to untick (PLAN.md G3).
    ///
    /// Only the status is sent: a change of one field never undoes a change
    /// of another field made on another device (§4.6). No completed date
    /// either: Graph records the day itself (decision 33). Setting a value
    /// rather than flipping it makes the request safe to send again after a
    /// timeout.
    ///
    /// Graph answers with the whole task, which is not read: the refresh
    /// that follows a write reads the task as My Day has it.
    ///
    /// - Throws: `APIError.status(404)` when the task no longer exists:
    ///   deleted on another device, or moved to another list, which gives it
    ///   a new ID (G6).
    public func setCompleted(_ isCompleted: Bool, taskID: String, listID: String) async throws {
        let url = Self.baseURL
            .appending(path: "me/todo/lists")
            .appending(idSegment: listID)
            .appending(path: "tasks")
            .appending(idSegment: taskID)
        let body = try JSONEncoder().encode(["status": isCompleted ? "completed" : "notStarted"])
        _ = try await client.send(
            HTTPRequest(
                method: .patch,
                url: url,
                headers: ["Content-Type": "application/json", "Accept": "application/json"],
                body: body
            ),
            to: .graph
        )
    }

    /// Gives the task `taskID` of the list `listID` the due date `day`:
    /// `PATCH /me/todo/lists/{listId}/tasks/{taskId}` with `{"dueDateTime":
    /// {"dateTime": "2026-11-15T12:00:00", "timeZone": "UTC"}}` for November 15.
    /// The official fallback puts a task added in the panel among today's
    /// tasks this way, where My Day cannot be reached (§4.4, step 6.2).
    ///
    /// A due date is a calendar day, and Graph keeps the date it is given
    /// rather than an instant (G18): the start of November 15 in Paris
    /// written in UTC, `2026-11-14T23:00:00`, the shape Graph *returns* for
    /// that day (G12), was saved as November 14. Noon in UTC is the day
    /// whether Graph keeps the date as written or reads it in any zone from
    /// UTC−11 to UTC+11, so the Mac's own zone does not matter. Graph then
    /// returns it as local midnight, which the app reads back as `day`
    /// (decision 31).
    ///
    /// Only the due date is sent. Setting a value makes the request safe to
    /// send again; Graph's answer, the whole task, is not read.
    ///
    /// - Throws: `APIError.status(404)` when the task no longer exists.
    public func setDueDay(_ day: LocalDay, taskID: String, listID: String) async throws {
        let url = Self.baseURL
            .appending(path: "me/todo/lists")
            .appending(idSegment: listID)
            .appending(path: "tasks")
            .appending(idSegment: taskID)
        let dueDateTime = ["dateTime": Self.dateTimeText(day.noon(in: .gmt)), "timeZone": "UTC"]
        let body = try JSONEncoder().encode(["dueDateTime": dueDateTime])
        _ = try await client.send(
            HTTPRequest(
                method: .patch,
                url: url,
                headers: ["Content-Type": "application/json", "Accept": "application/json"],
                body: body
            ),
            to: .graph
        )
    }

    /// Creates an open task titled `title` in the list `listID`:
    /// `POST /me/todo/lists/{listId}/tasks` with `{"title": …}`, as M0 did
    /// (E5). Graph answers 201 with the new task, whose ID the app needs
    /// for everything that follows.
    ///
    /// Graph knows nothing of My Day (G1): the task is in its list only,
    /// until Substrate puts it in My Day (`MyDayService.setMyDay`).
    ///
    /// Unlike a tick, this is not safe to send twice: each `POST` makes a
    /// task. `AuthorizedClient` sends it again only after a 401, which
    /// Graph answers before it creates anything.
    ///
    /// - Returns: the task as Graph created it, in `listID`.
    public func createTask(title: String, listID: String) async throws -> TodoTask {
        let url = Self.baseURL
            .appending(path: "me/todo/lists")
            .appending(idSegment: listID)
            .appending(path: "tasks")
        let body = try JSONEncoder().encode(["title": title])
        let response = try await client.send(
            HTTPRequest(
                method: .post,
                url: url,
                headers: ["Content-Type": "application/json", "Accept": "application/json"],
                body: body
            ),
            to: .graph
        )
        do {
            return TodoTask(graph: try JSONDecoder().decode(GraphTask.self, from: response.body), listID: listID)
        } catch {
            throw APIError.invalidResponse
        }
    }

    /// An instant as the filters of M0 wrote it: `2026-11-14T12:00:00Z`, in
    /// UTC, to the second.
    private static func filterText(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle())
    }

    /// An instant as the `dateTime` of Graph's `dateTimeTimeZone`, in UTC and
    /// without a zone, which the object names apart: `2026-11-15T12:00:00`.
    private static func dateTimeText(_ date: Date) -> String {
        date.formatted(
            Date.ISO8601FormatStyle(timeZone: .gmt)
                .year().month().day()
                .dateTimeSeparator(.standard)
                .time(includingFractionalSeconds: false)
        )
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
