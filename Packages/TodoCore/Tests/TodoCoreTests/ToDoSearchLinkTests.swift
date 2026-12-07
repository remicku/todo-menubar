import Foundation
import Testing
@testable import TodoCore

@Suite("ToDoSearchLink")
struct ToDoSearchLinkTests {
    /// The text after `ms-to-do://search/`, as it is written in the link.
    private func encodedText(of title: String) -> String? {
        guard let link = ToDoSearchLink.url(for: title)?.absoluteString,
              link.hasPrefix(ToDoSearchLink.prefix)
        else { return nil }
        return String(link.dropFirst(ToDoSearchLink.prefix.count))
    }

    /// What the To Do app searches for, read as it reads the link (M11,
    /// step 6.5): the path's components, decoded by Foundation, must be the
    /// root and one more, which the app decodes again. `nil` where the app
    /// shows no search.
    private func searchText(in url: URL?) -> String? {
        guard let url, url.scheme == "ms-to-do", url.host() == "search",
              let components = (url as NSURL).pathComponents,
              components.count == 2, components[0] == "/"
        else { return nil }
        return components[1].removingPercentEncoding
    }

    @Test("A plain title is encoded twice")
    func plainTitle() {
        let url = ToDoSearchLink.url(for: "test spike")
        #expect(url?.absoluteString == "ms-to-do://search/test%2520spike")
        #expect(url?.scheme == "ms-to-do")
        #expect(url?.host() == "search")
    }

    @Test("The reading of the owner's checks: a / encoded once gives no search, encoded twice it does")
    func readingModel() {
        // The links the owner opened in step 6.5, and what To Do showed.
        #expect(searchText(in: URL(string: "ms-to-do://search/a%2Fb")) == nil)
        #expect(searchText(in: URL(string: "ms-to-do://search/Test%20%C3%A9%20a%3Fb%23c%2Bd%20%26%20e")) == "Test é a?b#c+d & e")
        #expect(searchText(in: URL(string: "ms-to-do://search/Test%20%C3%A9%252Fa%3Fb%23c%2Bd%20%26%20e")) == "Test é/a?b#c+d & e")
    }

    @Test("Letters, digits and -._~ are written as they are")
    func unreservedCharacters() {
        #expect(encodedText(of: "Read-ch.3_v2~final") == "Read-ch.3_v2~final")
    }

    @Test("Characters that mean something in a URL are encoded twice", arguments: [
        ("a/b", "a%252Fb"),
        ("why?", "why%253F"),
        ("#1", "%25231"),
        ("50%", "50%2525"),
        ("1+1", "1%252B1"),
        ("salt & pepper", "salt%2520%2526%2520pepper"),
        ("a=b;c:d@e", "a%253Db%253Bc%253Ad%2540e"),
    ])
    func reservedCharacters(title: String, encoded: String) {
        #expect(encodedText(of: title) == encoded)
    }

    @Test("Accents and emoji are encoded as their UTF-8 bytes, twice")
    func nonASCII() {
        #expect(encodedText(of: "Réviser") == "R%25C3%25A9viser")
        #expect(encodedText(of: "☕") == "%25E2%2598%2595")
    }

    @Test("The ends are trimmed, the spaces inside kept")
    func trimming() {
        #expect(encodedText(of: "  Buy  milk \n") == "Buy%2520%2520milk")
    }

    @Test("A blank title gives no link", arguments: ["", "   ", "\n\t "])
    func blank(title: String) {
        #expect(ToDoSearchLink.url(for: title) == nil)
    }

    @Test("To Do reads the title back whole", arguments: [
        "Buy stamps",
        "Hand in the compilers assignment",
        "Appeler l’école à 8 h ?",
        "Test é/a?b#c+d & e",
        "a/b/c",
        "/leading and trailing/",
        "50%",
        "100%20 sure",
        "%2F",
        "Ünïcödé 🧪 & co.",
        "path/../trick",
    ])
    func toDoReadsTheTitle(title: String) {
        let url = ToDoSearchLink.url(for: title)
        #expect(searchText(in: url) == title)
        #expect(url?.query() == nil)
        #expect(url?.fragment() == nil)
    }
}
