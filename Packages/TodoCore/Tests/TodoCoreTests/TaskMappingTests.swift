import Foundation
import Testing
@testable import TodoCore

@Suite("Tasks from the My Day feed")
struct SubstrateTaskTests {
    @Test("The fixture gives seven tasks: one completed, two without order, all in My Day")
    func feed() throws {
        let tasks = try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))

        #expect(tasks.count == 7)
        #expect(tasks.filter(\.isCompleted).map(\.id) == ["fake-id-0045"])
        #expect(tasks.filter { $0.myDayOrder == nil }.map(\.id) == ["fake-id-0044", "fake-id-0045"])
        #expect(tasks.allSatisfy { $0.isInMyDay })
        // The feed sorts like the official apps (S4): orders descending.
        let orders = tasks.compactMap(\.myDayOrder)
        #expect(orders == orders.sorted(by: >))
        #expect(orders.first == (try instant("2026-11-15T05:09:24Z")))
        // Two lists, and nothing from the fixture's other fields leaks in.
        #expect(Set(tasks.map(\.listID)) == ["fake-id-0001", "fake-id-0018"])
        #expect(tasks.allSatisfy { $0.dueDay == nil && !$0.isRecurring && $0.importance == .normal })
    }

    @Test("Every field of a task with a reminder")
    func reminderTask() throws {
        let tasks = try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))
        let task = try #require(tasks.first { $0.id == "fake-id-0041" })

        #expect(task.listID == "fake-id-0001")
        #expect(task.title == "Task 3")
        #expect(!task.isCompleted)
        #expect(task.importance == .normal)
        #expect(task.dueDay == nil)
        // `ReminderDateTime` is written in UTC, as an object.
        #expect(task.reminderDate == (try instant("2026-09-18T13:00:00Z")))
        #expect(task.isReminderOn)
        #expect(task.createdAt == (try instant("2026-09-17T17:43:25.2226331Z")))
        #expect(task.myDayOrder == (try instant("2026-11-15T03:24:30Z")))
        #expect(!task.isRecurring)
        #expect(task.isInMyDay)
    }

    @Test("A recurring task with a due date: DueDate is read as written")
    func dueAndRecurring() throws {
        let tasks = try feedTasks(fixtureData("myday_feed_due_recurring"), day: day(2026, 11, 14))
        let task = try #require(tasks.first)

        #expect(tasks.count == 1)
        #expect(task.dueDay == (try day(2023, 6, 25)))
        #expect(task.isRecurring)
        #expect(task.isInMyDay)
        #expect(task.myDayOrder == (try instant("2026-11-15T00:10:46Z")))
    }

    @Test("An empty feed is no task, not an error")
    func emptyFeed() throws {
        #expect(try feedTasks(fixtureData("myday_feed_empty"), day: day(2026, 11, 15)).isEmpty)
    }

    @Test("A task committed to another day is not taken for one of My Day", arguments: [
        (2026, 11, 14), (2026, 11, 16),
    ])
    func otherDay(year: Int, month: Int, day dayNumber: Int) throws {
        let tasks = try feedTasks(fixtureData("myday_feed"), day: day(year, month, dayNumber))
        #expect(tasks.count == 7)
        #expect(tasks.allSatisfy { !$0.isInMyDay })
    }

    @Test("The three shapes of a collection give the same tasks (S9)")
    func collectionShapes() throws {
        let expected = try feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15))
        let items = try #require(fixtureJSON("myday_feed")["Value"] as? [Any])

        for shape in [["value": items] as Any, items as Any] {
            #expect(try feedTasks(jsonData(shape), day: day(2026, 11, 15)) == expected)
        }
    }

    @Test("A date can be an object, a bare string or a date alone (S9)")
    func dateShapes() throws {
        let task = try editedFeedTask([
            "CommittedDay": ["DateTime": "2026-11-15T00:00:00.0000000", "TimeZone": "UTC"],
            "CommittedOrder": ["DateTime": "2026-11-15T05:09:24.0000000", "TimeZone": "UTC"],
            "DueDate": ["DateTime": "2023-06-25T00:00:00.0000000", "TimeZone": "UTC"],
            "ReminderDateTime": "2026-09-18T13:00:00Z",
            "CreatedDateTime": ["DateTime": "2026-11-14T23:24:46.8330981", "TimeZone": "UTC"],
            "IsReminderOn": true,
        ])

        #expect(task.isInMyDay)
        #expect(task.myDayOrder == (try instant("2026-11-15T05:09:24Z")))
        #expect(task.dueDay == (try day(2023, 6, 25)))
        #expect(task.reminderDate == (try instant("2026-09-18T13:00:00Z")))
        #expect(task.createdAt == (try instant("2026-11-14T23:24:46.8330981Z")))

        // `CommittedDay` as the PATCH writes it (S7): a date alone.
        #expect(try editedFeedTask(["CommittedDay": "2026-11-15"]).isInMyDay)
    }

    @Test("Fields the app can do without may be missing or null", arguments: [false, true])
    func optionalFields(asNull: Bool) throws {
        let keys = [
            "Status", "Importance", "CommittedDay", "CommittedOrder", "DueDate", "IsReminderOn",
            "ReminderDateTime", "CreatedDateTime", "Recurrence",
        ]
        let changes = Dictionary(uniqueKeysWithValues: keys.map { ($0, asNull ? NSNull() as Any : nil) })

        let task = try editedFeedTask(changes)

        #expect(task.id == "fake-id-0036")
        #expect(task.title == "Task 1")
        #expect(!task.isCompleted)
        #expect(task.importance == .normal)
        #expect(task.dueDay == nil)
        #expect(task.reminderDate == nil)
        #expect(!task.isReminderOn)
        #expect(task.createdAt == nil)
        #expect(task.myDayOrder == nil)
        #expect(!task.isRecurring)
        // Without `CommittedDay`, nothing says the task is in My Day.
        #expect(!task.isInMyDay)
    }

    @Test("A status and an importance Microsoft adds one day read as open and normal")
    func unknownEnumValues() throws {
        // Made-up values: none was seen in M0.
        let task = try editedFeedTask(["Status": "Archived", "Importance": "Critical"])
        #expect(!task.isCompleted)
        #expect(task.importance == .normal)
    }

    @Test("A task without its ID, list or title makes the whole answer unreadable", arguments: [
        "Id", "ParentFolderId", "Subject",
    ])
    func requiredFields(key: String) throws {
        #expect(throws: DecodingError.self) { try editedFeedTask([key: nil]) }
        #expect(throws: DecodingError.self) { try editedFeedTask([key: NSNull()]) }
    }
}

@Suite("Tasks from Graph")
struct GraphTaskTests {
    @Test("Every Graph task fixture decodes")
    func fixtures() throws {
        let dated = try graphTasks(fixtureData("graph_tasks"))
        #expect(dated.count == 20)
        #expect(dated.filter { !$0.isCompleted }.map(\.id) == ["fake-id-0047", "fake-id-0065"])
        #expect(dated.allSatisfy { $0.dueDay != nil && $0.isRecurring })

        let open = try graphTasks(fixtureData("graph_tasks_open"))
        #expect(open.count == 5)
        #expect(open.allSatisfy { !$0.isCompleted && !$0.isRecurring })

        let created = try JSONDecoder().decode(GraphTask.self, from: fixtureData("graph_task_created"))
        let task = TodoTask(graph: created, listID: "fake-id-0001")
        #expect(task.id == "fake-id-0045")
        #expect(task.title == "Task 1")
        #expect(!task.isCompleted)
        #expect(task.dueDay == nil)
        #expect(task.createdAt == (try instant("2026-11-14T23:23:44.2055425Z")))

        // The list comes from the request, and Graph has no My Day (G1).
        for task in dated + open + [task] {
            #expect(task.listID == "fake-id-0001")
            #expect(task.myDayOrder == nil)
            #expect(!task.isInMyDay)
        }
    }

    @Test("A missing dueDateTime is no due day")
    func noDueDate() throws {
        let open = try graphTasks(fixtureData("graph_tasks_open"))
        #expect(open.allSatisfy { $0.dueDay == nil })
    }

    @Test("Every due date of the fixture, at T22:00 or T23:00 in UTC, is the next calendar day")
    func fixtureDueDays() throws {
        let raw = try #require(fixtureJSON("graph_tasks")["value"] as? [[String: Any]])
        let tasks = try graphTasks(fixtureData("graph_tasks"))
        #expect(raw.count == tasks.count)

        for (json, task) in zip(raw, tasks) {
            let due = try #require((json["dueDateTime"] as? [String: Any])?["dateTime"] as? String)
            // Midnight in Paris: 22:00 UTC in summer, 23:00 in winter (G12).
            #expect(due.contains("T22:00:00") || due.contains("T23:00:00"))
            let utcDay = try #require(LocalDay(isoPrefix: due))
            #expect(task.dueDay == utcDay.advanced(by: 1))
        }
    }

    @Test("Due dates from Graph follow decision 31", arguments: [
        ("2023-06-24T22:00:00.0000000", "2023-06-25"), // Paris, summer time
        ("2022-02-26T23:00:00.0000000", "2022-02-27"), // Paris, winter time
        ("2026-11-15T00:00:00.0000000", "2026-11-15"), // UTC
        ("2026-11-15T11:00:00.0000000", "2026-11-15"), // UTC−11, Pago Pago
        ("2026-11-14T12:00:00.0000000", "2026-11-15"), // UTC+12, Fiji
        ("2026-03-29T22:00:00.0000000", "2026-03-30"), // Paris, the day after summer time starts
        ("2026-10-25T23:00:00.0000000", "2026-10-26"), // Paris, the day after it ends
    ])
    func dueDayRule(dateTime: String, expected: String) throws {
        let task = try graphTask(dueDateTime: ["dateTime": dateTime, "timeZone": "UTC"])
        #expect(task.dueDay?.isoString == expected)
    }

    @Test("A due date the app cannot place gives no due day, never a crash", arguments: [
        ("9999-12-31T23:00:00.0000000", "UTC"), // the next day is year 10000
        ("0001-01-01T00:00:00+13:00", "UTC"), // the instant falls before year 1
        ("2026-11-15T00:00:00.0000000", "Romance Standard Time"), // a Windows zone name
        ("2026-11-15", "UTC"), // no time
        ("garbage", "UTC"),
    ])
    func unplaceableDueDate(dateTime: String, timeZone: String) throws {
        let task = try graphTask(dueDateTime: ["dateTime": dateTime, "timeZone": timeZone])
        #expect(task.dueDay == nil)
    }

    @Test("The same task has the same due day from both APIs")
    func sameDueDayInBothAPIs() throws {
        let fromGraph = try #require(graphTasks(fixtureData("graph_tasks")).first { $0.id == "fake-id-0047" })
        let fromFeed = try #require(feedTasks(fixtureData("myday_feed_due_recurring"), day: day(2026, 11, 14)).first)

        #expect(fromFeed.id == fromGraph.id)
        #expect(fromGraph.dueDay == (try day(2023, 6, 25)))
        #expect(fromFeed.dueDay == fromGraph.dueDay)
        #expect(fromFeed.isRecurring && fromGraph.isRecurring)
    }

    @Test("A task read from both APIs gives the same values, My Day aside", arguments: [
        "fake-id-0041", "fake-id-0042", "fake-id-0043",
    ])
    func sameTaskInBothAPIs(id: String) throws {
        let fromGraph = try #require(graphTasks(fixtureData("graph_tasks_open")).first { $0.id == id })
        let fromFeed = try #require(feedTasks(fixtureData("myday_feed"), day: day(2026, 11, 15)).first { $0.id == id })

        #expect(fromGraph.listID == fromFeed.listID)
        #expect(fromGraph.title == fromFeed.title)
        #expect(fromGraph.isCompleted == fromFeed.isCompleted)
        #expect(fromGraph.importance == fromFeed.importance)
        #expect(fromGraph.dueDay == fromFeed.dueDay)
        #expect(fromGraph.reminderDate == fromFeed.reminderDate)
        #expect(fromGraph.isReminderOn == fromFeed.isReminderOn)
        #expect(fromGraph.createdAt == fromFeed.createdAt)
        #expect(fromGraph.isRecurring == fromFeed.isRecurring)
        // Only the feed knows My Day.
        #expect(fromFeed.isInMyDay && fromFeed.myDayOrder != nil)
        #expect(!fromGraph.isInMyDay && fromGraph.myDayOrder == nil)
    }

    @Test("Importance and reminders from Graph")
    func importanceAndReminder() throws {
        let open = try graphTasks(fixtureData("graph_tasks_open"))
        #expect(open.filter { $0.importance == .high }.map(\.id) == ["fake-id-0068"])
        #expect(open.filter(\.isReminderOn).map(\.id) == ["fake-id-0041", "fake-id-0043"])
        let reminder = try #require(open.first { $0.id == "fake-id-0043" }?.reminderDate)
        #expect(reminder == (try instant("2026-02-08T10:00:00Z")))
    }
}

@Suite("Lists from Graph")
struct TaskListTests {
    @Test("The two built-in lists are recognized, with Microsoft's names kept")
    func builtInLists() throws {
        let page = try JSONDecoder().decode(GraphPage<GraphTaskList>.self, from: fixtureData("graph_lists"))
        let lists = page.value.map(TaskList.init(graph:))

        #expect(lists.count == 35)
        #expect(lists.first == TaskList(id: "fake-id-0001", name: "Tâches", wellKnown: .defaultList))
        #expect(lists.last?.wellKnown == .flaggedEmails)
        #expect(lists.last?.name == "Flagged Emails")
        #expect(lists.dropFirst().dropLast().allSatisfy { $0.wellKnown == nil })
    }

    @Test("A wellknownListName that is none, missing or new is a plain list", arguments: [
        "none", nil, "somethingNew",
    ])
    func plainList(wellknownListName: String?) {
        let list = TaskList(graph: GraphTaskList(id: "fake-id-0002", displayName: "List A", wellknownListName: wellknownListName))
        #expect(list == TaskList(id: "fake-id-0002", name: "List A", wellKnown: nil))
    }
}

// MARK: - Helpers

/// The tasks of a feed answer, as the app maps them for `day`.
func feedTasks(_ data: Data, day: LocalDay) throws -> [TodoTask] {
    try JSONDecoder().decode(SubstrateCollection<SubstrateTask>.self, from: data).items
        .map { TodoTask(substrate: $0, feedDay: day) }
}

/// The tasks of a page of Graph tasks, read from the list `fake-id-0001`
/// (the list of every Graph task fixture).
func graphTasks(_ data: Data) throws -> [TodoTask] {
    try JSONDecoder().decode(GraphPage<GraphTask>.self, from: data).value
        .map { TodoTask(graph: $0, listID: "fake-id-0001") }
}

/// A fixture as plain JSON objects, so that a test can change one field.
/// Fixtures themselves are real responses, sanitized, and never edited by
/// hand: a made-up response proves nothing about the API. A shape no
/// response had is built inside the test that needs it.
func fixtureJSON(_ name: String) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: fixtureData(name)) as? [String: Any])
}

func jsonData(_ object: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}

/// The first task of `myday_feed.json` with `changes` applied, mapped for
/// November 15, the day of that feed. A `nil` value removes the key,
/// `NSNull()` writes `null`.
private func editedFeedTask(_ changes: [String: Any?]) throws -> TodoTask {
    var items = try #require(fixtureJSON("myday_feed")["Value"] as? [[String: Any]])
    for (key, value) in changes {
        items[0][key] = value
    }
    return try #require(feedTasks(jsonData(["Value": [items[0]]]), day: day(2026, 11, 15)).first)
}

/// A Graph task with only the required fields and a due date.
private func graphTask(dueDateTime: [String: String]) throws -> TodoTask {
    let json: [String: Any] = ["id": "fake-id-0001", "title": "Task 1", "dueDateTime": dueDateTime]
    return TodoTask(graph: try JSONDecoder().decode(GraphTask.self, from: jsonData(json)), listID: "fake-id-0001")
}
