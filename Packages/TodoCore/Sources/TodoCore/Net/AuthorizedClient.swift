import Foundation
import os

/// Sends requests to Graph and Substrate with the access token of that API
/// (PLAN.md §4.2, §4.7). The API clients, `GraphAPI` and `SubstrateAPI`,
/// reach the network through it and through nothing else.
///
/// - **The token goes to its own API's host only, over HTTPS**:
///   `graph.microsoft.com` for Graph, `substrate.office.com` for Substrate.
///   A URL taken from a response, such as a next-page link, is checked like
///   any other, before a token is even asked for.
/// - **A 401 gets one new token and one more try.** The provider thought its
///   token good, and the API refused it: revoked, or minted before a change of
///   consent. A second 401 is not about the token's age, and is reported.
/// - **Any status other than 2xx is thrown as `APIError.status`**, with the
///   wait that `Retry-After` asks for on a 429 or a 503, and Microsoft's error
///   code. The client does not wait itself: the caller's schedule does (step
///   3.6), and a request never holds its caller for a minute.
/// - Errors of the network (`URLError`) and of the token provider
///   (`OAuthError`, `CancellationError`) pass through as they are.
///   `RetryPolicy.classify` sorts all of them.
///
/// The 15 s timeout and the refusal of redirects belong to
/// `URLSessionHTTPClient` (step 2.1).
public struct AuthorizedClient: Sendable {
    private let http: any HTTPClient
    private let tokens: AccessTokenProvider
    private let now: @Sendable () -> Date

    /// The subsystem is the app's bundle identifier (decision 22). Lines
    /// name an API, never a URL: URLs hold list and task IDs.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "AuthorizedClient"
    )

    /// - Parameters:
    ///   - http: sends the requests: `URLSessionHTTPClient` in the app.
    ///   - tokens: the one provider of the app, shared with the sign-in.
    ///   - now: the clock that turns a `Retry-After` date into a wait.
    public init(http: any HTTPClient, tokens: AccessTokenProvider, now: @escaping @Sendable () -> Date = { Date() }) {
        self.http = http
        self.tokens = tokens
        self.now = now
    }

    /// Sends `request` to `resource` with that API's access token, and returns
    /// the answer if its status is 2xx.
    ///
    /// The request goes out at most twice, and twice only after a 401, so a
    /// `POST` is never sent again once the API has accepted its token.
    ///
    /// - Throws: `APIError.untrustedHost` before anything is sent, when the URL
    ///   is not HTTPS on the API's own host; `APIError.status` for any other
    ///   answer than 2xx; whatever the provider or the network threw.
    public func send(_ request: HTTPRequest, to resource: APIResource) async throws -> HTTPResponse {
        guard Self.mayReceiveToken(request.url, for: resource) else {
            // Only the host: the rest of a link holds list and task IDs.
            throw APIError.untrustedHost(request.url.host())
        }
        var response = try await send(request, with: tokens.token(for: resource))
        if response.status == 401 {
            // Logged: a run of these, then "Sign-in required", is how a
            // revoked access shows in the log (step 6.6).
            Self.logger.notice("401 from \(String(describing: resource), privacy: .public): one more try with a new token")
            response = try await send(request, with: tokens.forceRefresh(resource))
        }
        guard (200..<300).contains(response.status) else {
            throw APIError.status(response.status, retryAfter: retryAfter(in: response), code: errorCode(in: response))
        }
        return response
    }

    private func send(_ request: HTTPRequest, with token: AccessToken) async throws -> HTTPResponse {
        var request = request
        request.headers["Authorization"] = "Bearer \(token.value)"
        return try await http.send(request)
    }

    /// Whether `url` may carry an access token for `resource`: HTTPS, the
    /// API's own host, the default port. Scheme and host are compared without
    /// case, as URLs define them; `URL` keeps the case it was given.
    static func mayReceiveToken(_ url: URL, for resource: APIResource) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host()?.lowercased() == resource.host
            && (url.port == nil || url.port == 443)
    }

    /// The wait asked for by a 429 (throttling, G9) or a 503 (a service down
    /// for a while): `nil` for any other status, or without the header.
    private func retryAfter(in response: HTTPResponse) -> Duration? {
        guard response.status == 429 || response.status == 503,
              let value = response.value(forHeader: "Retry-After")
        else { return nil }
        return RetryPolicy.retryAfter(value, now: now())
    }

    /// Microsoft's code for the error, read from the body both APIs send with
    /// an error status: `{"error": {"code": "invalidRequest", "message": "…"}}`
    /// (PLAN.md S9). `nil` when the body is not that, such as the plain text
    /// of a proxy.
    ///
    /// The message is not kept. It is English text for developers, which the
    /// app never shows (decision 18), and Substrate's can quote the path of
    /// the request ("Endpoint not supported: v1/myDayFeed"), which holds list
    /// and task IDs in the write of step 4.3 (S9).
    private func errorCode(in response: HTTPResponse) -> String? {
        try? JSONDecoder().decode(ErrorBody.self, from: response.body).error.code
    }
}

/// The error body of Graph and Substrate, reduced to the code. The token
/// endpoint writes another shape (`{"error": "invalid_grant"}`, A9), which
/// `OAuthClient` reads; here it gives no code.
private struct ErrorBody: Decodable {
    struct Detail: Decodable {
        let code: String?
    }

    let error: Detail
}

extension APIResource {
    /// The one host that receives this API's access tokens.
    var host: String {
        switch self {
        case .graph: "graph.microsoft.com"
        // With a token issued for `outlook.office.com` (PLAN.md S1, S2).
        case .substrate: "substrate.office.com"
        }
    }
}

/// Why a request to Graph or Substrate failed, when the API is the reason.
/// The network's failures come through as `URLError`, the token's as
/// `OAuthError`; `RetryPolicy.classify` sorts all of them.
public enum APIError: Error, Equatable, Sendable {
    /// The API answered with this status, which is not 2xx. A 401 comes here
    /// only after the retry with a new token. `retryAfter` is the wait that a
    /// 429 or a 503 asked for with `Retry-After`, at most a minute; `nil`
    /// without one. `code` is Microsoft's name for the error, such as
    /// `invalidRequest` or `activityLimitReached` (G15, S9), when the body
    /// gives one: it says more in a log than the status alone. What the app
    /// does next depends on the status only (`RetryPolicy`).
    case status(Int, retryAfter: Duration? = nil, code: String? = nil)
    /// The answer is not the JSON the app expects.
    case invalidResponse
    /// The URL is not HTTPS on the API's own host: the request was not sent,
    /// and no token was asked for. Only the host is kept: the rest of a link
    /// holds IDs.
    case untrustedHost(String?)
}
