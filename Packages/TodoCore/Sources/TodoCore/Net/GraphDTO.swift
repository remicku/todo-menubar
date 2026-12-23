import Foundation

// What Microsoft Graph sends, decoded as it is, and the app's own models
// (`TodoTask`, `TaskList`) made from it.

/// One page of a Graph collection: `{"value": [...], "@odata.nextLink": "..."}`.
/// A collection longer than one page carries the link to the next page; the
/// last page has none (design.md G11).
struct GraphPage<Item: Decodable>: Decodable {
    let value: [Item]
    let nextLink: URL?

    enum CodingKeys: String, CodingKey {
        case value
        case nextLink = "@odata.nextLink"
    }
}

/// A To Do list (`todoTaskList`, design.md G5). Only the fields the app reads.
public struct GraphTaskList: Decodable, Sendable, Equatable {
    /// 104 characters of letters, digits, `-`, `_` and `=` (G17).
    public let id: String
    /// The name the person gave the list. The two built-in lists come with
    /// Microsoft's names, in mixed languages (G14): the app writes its own.
    public let displayName: String
    /// `defaultList`, `flaggedEmails` or `none` (G5). Kept as text, so that a
    /// value Microsoft adds one day still decodes.
    public let wellknownListName: String?

    public init(id: String, displayName: String, wellknownListName: String?) {
        self.id = id
        self.displayName = displayName
        self.wellknownListName = wellknownListName
    }
}

/// A task (`todoTask`, design.md G1). Only the fields the app reads.
///
/// Graph leaves out a field that has no value (`graph_tasks_open.json` has
/// no `dueDateTime`), so every field but the ID and the title is optional,
/// and an enum value Microsoft adds one day is read as the default.
struct GraphTask: Decodable, Sendable {
    let id: String
    let title: String
    let status: String?
    let importance: String?
    let isReminderOn: Bool?
    let reminderDateTime: DateTimeTimeZone?
    let dueDateTime: DateTimeTimeZone?
    /// A bare string with a `Z`, which `DateTimeTimeZone` also reads.
    let createdDateTime: DateTimeTimeZone?
    let recurrence: NonNull?
}

extension TodoTask {
    /// A task read from the list `listID`: Graph's tasks do not name their
    /// list, the request does.
    ///
    /// Graph knows nothing of My Day (G1), so a task read here is not in My
    /// Day as far as the app can tell: the tasks due today that the feed
    /// leaves out, and the tasks of the fallback (§4.4).
    init(graph task: GraphTask, listID: String) {
        self.init(
            id: task.id,
            listID: listID,
            title: task.title,
            isCompleted: Self.isCompleted(status: task.status),
            importance: Importance(wireValue: task.importance),
            // Local midnight converted to UTC (G12): decision 31. Never the
            // first ten characters, which are the day before east of UTC.
            dueDay: task.dueDateTime?.dayOfMidnight,
            reminderDate: task.reminderDateTime?.date,
            isReminderOn: task.isReminderOn ?? false,
            createdAt: task.createdDateTime?.date,
            myDayOrder: nil,
            isRecurring: task.recurrence != nil,
            isInMyDay: false
        )
    }
}

extension TaskList {
    init(graph list: GraphTaskList) {
        let wellKnown: WellKnown? = switch list.wellknownListName {
        case "defaultList": .defaultList
        case "flaggedEmails": .flaggedEmails
        // `none`, nothing, or a value Microsoft adds one day: a plain list.
        default: nil
        }
        self.init(id: list.id, name: list.displayName, wellKnown: wellKnown)
    }
}
