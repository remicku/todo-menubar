import Foundation

/// A To Do list, as the app keeps it (design.md G5). `Codable` for the snapshot
/// cache, like `TodoTask`.
public struct TaskList: Identifiable, Hashable, Sendable, Codable {
    /// 104 characters of letters, digits, `-`, `_` and `=` (G17); the same in
    /// both APIs (S1).
    public let id: String
    /// The name Microsoft returns. For the two built-in lists the app shows
    /// its own name instead, in the UI language (decision 32): Graph names
    /// the default list in the account's language and the flagged-email list
    /// in English (G14).
    public let name: String
    /// Which built-in list this is; `nil` for a list the person made.
    public let wellKnown: WellKnown?

    /// Graph's `wellknownListName`, without `none`.
    public enum WellKnown: String, Hashable, Sendable, Codable {
        /// The built-in "Tasks" list.
        case defaultList
        /// The list of emails flagged in Outlook.
        case flaggedEmails
    }

    /// Public for the app's SwiftUI previews, like `TodoTask.init`.
    public init(id: String, name: String, wellKnown: WellKnown?) {
        self.id = id
        self.name = name
        self.wellKnown = wellKnown
    }
}
