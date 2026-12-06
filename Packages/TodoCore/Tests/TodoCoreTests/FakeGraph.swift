import Foundation
import Synchronization
@testable import TodoCore

/// A `MyDayService` that answers what the test sets, and records the days it
/// was asked for and the writes it got.
actor FakeMyDayService: MyDayService {
    /// One call to `setMyDay(_:order:taskID:listID:)`.
    struct Write: Equatable, Sendable {
        let day: LocalDay?
        let order: Date?
        let taskID: String
        let listID: String
    }

    /// The tasks of My Day, whatever the day asked for.
    private(set) var feed: [TodoTask]
    /// When set, every read throws it instead.
    private var failure: (any Error)?
    private(set) var days: [LocalDay] = []
    /// Every write, in order, failed ones included.
    private(set) var writes: [Write] = []
    /// The answers to the next writes, in order: `nil` succeeds. Then all
    /// succeed.
    private var writeScript: [(any Error)?] = []

    init(feed: [TodoTask] = []) {
        self.feed = feed
    }

    func tasks(for day: LocalDay) async throws -> [TodoTask] {
        days.append(day)
        if let failure { throw failure }
        return feed
    }

    func setFeed(_ tasks: [TodoTask]) {
        feed = tasks
    }

    func setFailure(_ error: (any Error)?) {
        failure = error
    }

    func setMyDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws {
        writes.append(Write(day: day, order: order, taskID: taskID, listID: listID))
        if !writeScript.isEmpty, let error = writeScript.removeFirst() {
            throw error
        }
    }

    /// The answers to the writes to come, after those already scripted:
    /// `nil` succeeds.
    func scriptWrites(_ answers: [(any Error)?]) {
        writeScript += answers
    }
}

/// Graph and its sign-in server, as far as the providers use them: the
/// lists, and the open tasks of each list. A test changes what it holds
/// between two refreshes; `FakeHTTPClient(responder:)` asks it for answers.
///
/// It does not apply the `$filter` of a request: each list returns all its
/// tasks, and the provider's own check of the due day (decision 31) keeps
/// the right ones.
final class FakeGraph: Sendable {
    /// A task of a list, written as Graph writes it.
    struct TaskEntry: Sendable {
        var id: String
        /// Midnight in Paris on November 15, 2026, as Graph writes a due date
        /// (G12). `nil`: no due date, and Graph leaves the field out.
        var dueDateTime: String? = "2026-11-14T23:00:00.0000000"
        var createdDateTime: String?
        var status = "notStarted"

        var json: [String: Any] {
            var json: [String: Any] = [
                "id": id,
                "title": "Due \(id)",
                "status": status,
                "importance": "normal",
                "isReminderOn": false,
            ]
            json["dueDateTime"] = dueDateTime.map { ["dateTime": $0, "timeZone": "UTC"] }
            json["createdDateTime"] = createdDateTime
            return json
        }
    }

    struct State: Sendable {
        var lists: [GraphTaskList]
        var tasks: [String: [TaskEntry]] = [:]
        /// A status other than 200 for the lists.
        var listsStatus = 200
        /// A status other than 200 for the tasks of these lists.
        var failingLists: [String: Int] = [:]
    }

    /// `Mutex` (module `Synchronization`) lets the class be shared between
    /// tasks without an actor: `answer(_:)` is a plain function.
    private let state: Mutex<State>

    init(lists: [GraphTaskList], tasks: [String: [TaskEntry]] = [:]) {
        state = Mutex(State(lists: lists, tasks: tasks))
    }

    func change(_ body: (inout State) -> Void) {
        state.withLock { body(&$0) }
    }

    /// Graph's answer to `request`.
    func answer(_ request: HTTPRequest) throws -> HTTPResponse {
        if request.url.host() == "login.microsoftonline.com" {
            return try tokenAnswer()
        }
        let state = state.withLock { $0 }
        if request.readsLists {
            guard state.listsStatus == 200 else { return .text(state.listsStatus, "") }
            return try .json(200, ["value": state.lists.map(Self.json(of:))])
        }
        if let listID = request.sweptListID {
            if let status = state.failingLists[listID] {
                return .text(status, "")
            }
            return try .json(200, ["value": (state.tasks[listID] ?? []).map(\.json)])
        }
        return .text(404, "")
    }

    private static func json(of list: GraphTaskList) -> [String: Any] {
        var json: [String: Any] = ["id": list.id, "displayName": list.displayName]
        json["wellknownListName"] = list.wellknownListName
        return json
    }
}

extension HTTPRequest {
    /// The list a due-today request asks, `nil` for any other request.
    var sweptListID: String? {
        // `/v1.0/me/todo/lists/<list ID>/tasks`, the ID decoded.
        let parts = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        guard parts.count == 6, Array(parts[..<4]) == ["v1.0", "me", "todo", "lists"], parts[5] == "tasks"
        else { return nil }
        return parts[4]
    }

    /// Whether this is a read of the lists.
    var readsLists: Bool {
        url.path(percentEncoded: false) == "/v1.0/me/todo/lists"
    }
}
