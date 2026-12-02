import Foundation

// What Microsoft Graph sends, decoded as it is. The app's own models
// (`TodoTask`, `TaskList`) are built from these in step 3.1.

/// One page of a Graph collection: `{"value": [...], "@odata.nextLink": "..."}`.
/// A collection longer than one page carries the link to the next page; the
/// last page has none (PLAN.md G11).
struct GraphPage<Item: Decodable>: Decodable {
    let value: [Item]
    let nextLink: URL?

    enum CodingKeys: String, CodingKey {
        case value
        case nextLink = "@odata.nextLink"
    }
}

/// A To Do list (`todoTaskList`, PLAN.md G5). Only the fields the app reads.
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
