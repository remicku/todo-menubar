import Foundation

/// The link that opens the To Do Mac app on a search for a task's title
/// (PLAN.md decision 30, step 6.5).
///
/// No link opens a given task in the Mac app: it ignores the IDs the APIs
/// return. `ms-to-do://search/{text}` shows its search view with that text,
/// and the task among the results (M11, M0 E10).
public enum ToDoSearchLink {
    /// The link that searches for `title`, or `nil` when the title is blank.
    ///
    /// The title is searched as Microsoft has it, without the spaces and
    /// line breaks at its ends, and percent-encoded twice, because the To
    /// Do app decodes it twice (M11, seen in step 6.5). It first splits the
    /// link's path into components, decoding them: a `/` encoded once
    /// (`%2F`) becomes a separator there, the link has one component too
    /// many, and the app shows no search. It then decodes the component
    /// again: a `%` in the title would be read as the start of an escape.
    /// Encoded twice, the title has neither after the first decoding, and
    /// the second gives it back whole.
    ///
    /// Each pass encodes every character but letters, digits and `-._~`,
    /// accents and emoji as their UTF-8 bytes.
    public static func url(for title: String) -> URL? {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let once = text.addingPercentEncoding(withAllowedCharacters: unreserved),
              let twice = once.addingPercentEncoding(withAllowedCharacters: unreserved)
        else { return nil }
        return URL(string: prefix + twice)
    }

    /// The scheme and route the M0 spike opened (E10).
    static let prefix = "ms-to-do://search/"

    /// RFC 3986's unreserved characters. `addingPercentEncoding` encodes
    /// every character outside ASCII whatever the set holds (a planted
    /// `.alphanumerics` changed nothing in step 6.5); written out, the set
    /// says what it keeps.
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
}
