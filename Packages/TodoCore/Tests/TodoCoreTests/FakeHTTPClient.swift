import Foundation
import TodoCore

/// An `HTTPClient` that never touches the network: it answers with the
/// responses the test prepared, in order, or with a function of each request,
/// and records every request it gets.
///
/// A test can also hold the requests back (`hold()`), to see what other
/// callers do while a request is out, then let them through (`release()`), or
/// one at a time (`releaseOne()`).
///
/// An actor, because the code under test may call it from any task: the
/// actor keeps its lists safe without a lock.
actor FakeHTTPClient: HTTPClient {
    private var answers: [HTTPResponse]
    /// Answers by request instead of in order, for callers whose requests
    /// arrive in no set order (the due-today sweep).
    private let responder: (@Sendable (HTTPRequest) throws -> HTTPResponse)?
    private(set) var requests: [HTTPRequest] = []

    private var isHolding = false
    /// Requests held back, each waiting to be resumed by `release()`.
    private var held: [CheckedContinuation<Void, Never>] = []
    /// Tests waiting for a number of requests to have arrived.
    private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(_ answers: HTTPResponse...) {
        self.answers = answers
        responder = nil
    }

    init(answers: [HTTPResponse]) {
        self.answers = answers
        responder = nil
    }

    /// Answers each request with `responder(request)`; a throw is a request
    /// that got no answer, like `URLError` from the network.
    init(responder: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse) {
        answers = []
        self.responder = responder
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let arrived = waiters.filter { $0.count <= requests.count }
        waiters.removeAll { $0.count <= requests.count }
        arrived.forEach { $0.continuation.resume() }

        if isHolding {
            await withCheckedContinuation { held.append($0) }
        }
        if let responder {
            return try responder(request)
        }
        // Out of answers: behave like a Mac with no network.
        guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        return answers.removeFirst()
    }

    /// From now on, requests wait in `send` until `release()`.
    func hold() {
        isHolding = true
    }

    /// Lets the held requests through, and the next ones too.
    func release() {
        isHolding = false
        let released = held
        held = []
        released.forEach { $0.resume() }
    }

    /// Lets one held request through, the oldest or the newest, and keeps
    /// holding the others and the next ones. Does nothing when none is held.
    func releaseOne(newest: Bool = false) {
        guard !held.isEmpty else { return }
        (newest ? held.removeLast() : held.removeFirst()).resume()
    }

    /// How many requests are held right now.
    var heldCount: Int {
        held.count
    }

    /// Returns once `count` requests have arrived, held or not.
    func waitForRequests(_ count: Int) async {
        guard requests.count < count else { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }
}

extension HTTPResponse {
    /// A response whose body is `text`, in UTF-8.
    static func text(_ status: Int, _ text: String) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "text/plain"], body: Data(text.utf8))
    }

    /// A response whose body is `object` written as JSON.
    static func json(_ status: Int, _ object: [String: Any]) throws -> HTTPResponse {
        HTTPResponse(
            status: status,
            headers: ["Content-Type": "application/json"],
            body: try JSONSerialization.data(withJSONObject: object)
        )
    }
}
