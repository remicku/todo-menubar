import Foundation
import TodoCore

/// An `HTTPClient` that never touches the network: it answers with the
/// responses the test prepared, in order, and records every request it gets.
///
/// An actor, because the code under test may call it from any task: the
/// actor keeps the two lists safe without a lock.
actor FakeHTTPClient: HTTPClient {
    private var answers: [HTTPResponse]
    private(set) var requests: [HTTPRequest] = []

    init(_ answers: HTTPResponse...) {
        self.answers = answers
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        // Out of answers: behave like a Mac with no network.
        guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        return answers.removeFirst()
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
