import Foundation

/// The HTTP methods the app uses: GET to read, POST to create and to talk to
/// the sign-in server, PATCH to change fields of a task (PLAN.md G3, S7).
public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case patch = "PATCH"
}

/// One HTTP request, as plain values: easy to build, to compare in a test and
/// to pass between tasks.
public struct HTTPRequest: Sendable, Equatable {
    public var method: HTTPMethod
    public var url: URL
    public var headers: [String: String]
    public var body: Data?

    public init(method: HTTPMethod, url: URL, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

/// One HTTP response. A 4xx or a 5xx is a response, not an error: the caller
/// decides what each status means.
public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }
}

extension HTTPResponse {
    /// The value of the header `name`, in whatever case the server wrote it.
    ///
    /// Header names ignore case (RFC 9110 §5.1), and `headers` does not:
    /// URLSession keeps each name as the server sent it, and HTTP/2 sends
    /// every name in lower case, so `Retry-After` can arrive as `retry-after`
    /// (PLAN.md P21).
    func value(forHeader name: String) -> String? {
        let name = name.lowercased()
        return headers.first { $0.key.lowercased() == name }?.value
    }
}

/// Sends HTTP requests. The app uses `URLSessionHTTPClient`; tests use a fake
/// that answers what the test prepared, so no test touches the network.
public protocol HTTPClient: Sendable {
    /// Returns whatever status the server answered. Throws only when no answer
    /// arrived: no network, a timeout, a TLS failure (`URLError`).
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

// MARK: - URLSession

/// `HTTPClient` over `URLSession`. Make one for the life of the app: it owns
/// its session.
///
/// It never follows a redirect: a 3xx comes back to the caller as a response.
/// None of the Microsoft endpoints the app calls redirects, and following one
/// could carry the request, bearer token included, to another host. The spike
/// refused redirects for the same reason (`spike/todo_spike.py`).
public final class URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    /// - Parameter timeout: seconds a request may take before it fails with
    ///   `URLError.timedOut`. PLAN.md §4.5 gives every request 15 s.
    public init(timeout: TimeInterval = 15) {
        // Ephemeral: whatever the session keeps lives in memory and dies with
        // the app. No cookies, which the APIs do not use (they take a bearer
        // token), and no response cache: a cached answer would be stale data
        // for a polling app, and a cache on disk would hold task titles.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        // "Request" is the longest wait for the next bytes, "resource" the
        // longest for the whole exchange. For small JSON answers both are the
        // same rule.
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        session = URLSession(configuration: configuration, delegate: RedirectRefusal(), delegateQueue: nil)
    }

    deinit {
        // A session keeps its delegate, and itself, alive until it is invalidated.
        session.finishTasksAndInvalidate()
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let (body, response) = try await session.data(for: urlRequest)
        guard let response = response as? HTTPURLResponse else {
            // An https URL always gives an HTTPURLResponse; this is for any other scheme.
            throw URLError(.badServerResponse)
        }
        // `allHeaderFields` is an Objective-C dictionary typed [AnyHashable: Any];
        // HTTP header names and values are strings.
        var headers: [String: String] = [:]
        for case let (name as String, value as String) in response.allHeaderFields {
            headers[name] = value
        }
        return HTTPResponse(status: response.statusCode, headers: headers, body: body)
    }
}

/// Answers every redirect with "do not follow" (returning `nil`). URLSession
/// then completes the task with the 3xx response itself.
private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    // `@concurrent`: runs on the shared pool, not on the caller's actor. Without
    // it, Swift 6.4.2 crashes while compiling this Objective-C delegate method
    // when approachable concurrency is on (PLAN.md P19). It changes nothing
    // here: URLSession calls its delegate from a queue of its own anyway.
    @concurrent func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

// MARK: - Form encoding

/// Writes name-value pairs as `application/x-www-form-urlencoded`: the body of
/// a token request, and the query of the sign-in URL (PLAN.md §4.3).
///
/// Only the unreserved characters of RFC 3986 (`A-Z a-z 0-9 - . _ ~`) are kept
/// as they are; every other byte of the UTF-8 text becomes `%XX`, spaces
/// included. `CharacterSet.urlQueryAllowed` would be wrong here: it lets `&`,
/// `=` and `+` through, and in a form `+` means a space. Microsoft's codes and
/// refresh tokens contain characters such as `!`, `*` and `$`.
enum FormEncoding {
    static func encode(_ fields: [(name: String, value: String)]) -> String {
        fields.map { "\(escape($0.name))=\(escape($0.value))" }.joined(separator: "&")
    }

    // Spelled out because `CharacterSet.alphanumerics` holds every Unicode letter, not only ASCII.
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    /// `text` with every character but the unreserved ones written `%XX`. The
    /// same rule serves for an ID in a URL path (`URL.appending(idSegment:)`).
    static func escape(_ text: String) -> String {
        // `nil` only for text that is not valid Unicode, which a Swift String cannot be.
        guard let escaped = text.addingPercentEncoding(withAllowedCharacters: unreserved) else {
            preconditionFailure("Percent-encoding failed on a valid string")
        }
        return escaped
    }
}

extension URL {
    /// This URL with `id` added as one more path segment, every character but
    /// the unreserved ones percent-encoded: list and task IDs end with `=`
    /// (PLAN.md G17), and the spike always sent them as `%3D`.
    ///
    /// `appending(path:)` and `appending(component:)` would leave `=` as it
    /// is, and given `%3D` they would encode the `%` a second time (`%253D`).
    /// `URLComponents.percentEncodedPath` takes the text as already encoded.
    func appending(idSegment id: String) -> URL {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            preconditionFailure("A URL that URLComponents cannot read: \(self)")
        }
        if !components.percentEncodedPath.hasSuffix("/") {
            components.percentEncodedPath += "/"
        }
        components.percentEncodedPath += FormEncoding.escape(id)
        // Only unreserved characters and `%XX` were added: always a valid URL.
        guard let url = components.url else { preconditionFailure("No URL after adding a path segment") }
        return url
    }
}
