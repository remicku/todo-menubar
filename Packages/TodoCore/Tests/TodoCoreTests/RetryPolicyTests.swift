import Foundation
import Testing
// `@testable` reaches `RetryPolicy.retryAfter(_:now:)`, which is internal.
@testable import TodoCore

@Suite("Retry policy")
struct RetryPolicyTests {
    typealias Kind = RetryPolicy.FailureKind

    // MARK: Statuses

    @Test("Each status lands in its class", arguments: [
        (400, Kind.structural),
        (401, .auth),
        (403, .structural),
        (404, .structural),
        (405, .structural),
        (409, .structural),
        (410, .structural),
        (408, .transient(retryAfter: nil)),
        (429, .transient(retryAfter: nil)),
        (500, .transient(retryAfter: nil)),
        (502, .transient(retryAfter: nil)),
        (503, .transient(retryAfter: nil)),
        (504, .transient(retryAfter: nil)),
        (302, .structural),  // a redirect the app did not follow
    ])
    func statuses(status: Int, expected: Kind) {
        #expect(RetryPolicy.classify(APIError.status(status)) == expected)
    }

    @Test("The wait a server asked for comes with the transient failure")
    func waitKept() {
        let error = APIError.status(429, retryAfter: .seconds(5))
        #expect(RetryPolicy.classify(error) == .transient(retryAfter: .seconds(5)))
    }

    // MARK: Other errors

    @Test("No answer from the network is transient", arguments: [
        URLError.Code.notConnectedToInternet,
        .networkConnectionLost,
        .timedOut,
        .cannotFindHost,
        .cannotConnectToHost,
        .secureConnectionFailed,
    ])
    func network(code: URLError.Code) {
        #expect(RetryPolicy.classify(URLError(code)) == .transient(retryAfter: nil))
    }

    @Test("A cancelled task, or a sign-out during a refresh, is no failure")
    func cancelled() {
        #expect(RetryPolicy.classify(CancellationError()) == .cancelled)
        // URLSession's own answer when the awaiting task is cancelled.
        #expect(RetryPolicy.classify(URLError(.cancelled)) == .cancelled)
    }

    @Test("Token errors", arguments: [
        (OAuthError.reauthenticationRequired, Kind.auth),
        (.notSignedIn, .auth),
        (.temporarilyUnavailable, .transient(retryAfter: nil)),
        (.invalidResponse, .transient(retryAfter: nil)),
        (.rejected(code: "invalid_scope"), .structural),
        (.rejected(code: nil), .structural),
    ])
    func tokens(error: OAuthError, expected: Kind) {
        #expect(RetryPolicy.classify(error) == expected)
    }

    @Test("An answer the app cannot use is structural")
    func unusableAnswer() {
        #expect(RetryPolicy.classify(APIError.invalidResponse) == .structural)
        #expect(RetryPolicy.classify(APIError.untrustedHost("graph.example.com")) == .structural)
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "test"))
        #expect(RetryPolicy.classify(decoding) == .structural)
    }

    @Test("An error the app does not know is transient")
    func unknown() {
        // A Keychain that cannot be read, while a token is refreshed.
        #expect(RetryPolicy.classify(StoreFailure()) == .transient(retryAfter: nil))
    }

    // MARK: Retry-After

    static let now = Date(timeIntervalSince1970: 1_800_000_000)  // Fri, 15 Jan 2027 08:00:00 GMT

    @Test("A number of seconds, at most a minute", arguments: [
        ("5", 5),
        ("0", 0),
        (" 7 ", 7),  // spaces around a header value are allowed
        ("60", 60),
        ("61", 60),
        ("3600", 60),
        ("99999999999999999999999", 60),  // more than an Int holds
    ])
    func seconds(value: String, expected: Int) {
        #expect(RetryPolicy.retryAfter(value, now: Self.now) == .seconds(expected))
    }

    @Test("A date, as a wait from now, at most a minute", arguments: [
        ("Fri, 15 Jan 2027 08:00:30 GMT", 30),
        ("Fri, 15 Jan 2027 08:00:00 GMT", 0),
        ("Fri, 15 Jan 2027 07:43:20 GMT", 0),  // already past
        ("Fri, 15 Jan 2027 08:02:00 GMT", 60),
    ])
    func date(value: String, expected: Int) {
        #expect(RetryPolicy.retryAfter(value, now: Self.now) == .seconds(expected))
    }

    @Test("Anything else asks for no wait", arguments: [
        "",
        "soon",
        "-1",
        "+5",
        "1.5",
        // The two obsolete date forms of RFC 9110, which Foundation does not
        // read (PLAN.md P21): the caller's backoff applies.
        "Friday, 15-Jan-27 08:00:30 GMT",
        "Fri Jan 15 08:00:30 2027",
    ])
    func unreadable(value: String) {
        #expect(RetryPolicy.retryAfter(value, now: Self.now) == nil)
    }

    // MARK: Backoff (§4.5)

    @Test("Backoff: 2 s, 5 s, 15 s, 60 s, then every 5 minutes")
    func backoff() {
        #expect((1...7).map { RetryPolicy.backoff(afterFailures: $0) } == [2, 5, 15, 60, 300, 300, 300].map { .seconds($0) })
    }

    @Test("The server's wait wins over the backoff, shorter or longer")
    func retryAfterWins() {
        #expect(RetryPolicy.delay(after: .transient(retryAfter: .seconds(30)), failures: 1) == .seconds(30))
        #expect(RetryPolicy.delay(after: .transient(retryAfter: .seconds(10)), failures: 6) == .seconds(10))
        #expect(RetryPolicy.delay(after: .transient(retryAfter: nil), failures: 3) == .seconds(15))
        #expect(RetryPolicy.delay(after: .structural, failures: 2) == .seconds(5))
    }

    @Test("No wait helps a refusal that needs a sign-in, nor work that was dropped")
    func noDelay() {
        #expect(RetryPolicy.delay(after: .auth, failures: 1) == nil)
        #expect(RetryPolicy.delay(after: .cancelled, failures: 1) == nil)
    }

    @Test("Only the lack of a connection means offline", arguments: [
        (URLError(.notConnectedToInternet) as any Error, true),
        (URLError(.networkConnectionLost), true),
        (URLError(.dataNotAllowed), true),
        (URLError(.internationalRoamingOff), true),
        (URLError(.timedOut), false),
        (URLError(.cannotFindHost), false),
        (URLError(.secureConnectionFailed), false),
        (APIError.status(503), false),
        (CancellationError(), false),
    ])
    func offline(error: any Error, expected: Bool) {
        #expect(RetryPolicy.isOffline(error) == expected)
    }

    @Test("Only a name that does not resolve, or a refused connection, means a host out of reach", arguments: [
        (URLError(.cannotFindHost) as any Error, true),
        (URLError(.cannotConnectToHost), true),
        (URLError(.dnsLookupFailed), true),
        (URLError(.timedOut), false),
        (URLError(.networkConnectionLost), false),
        (URLError(.notConnectedToInternet), false),
        (URLError(.secureConnectionFailed), false),
        (APIError.status(503), false),
        (APIError.status(404), false),
        (CancellationError(), false),
    ])
    func unreachableHost(error: any Error, expected: Bool) {
        #expect(RetryPolicy.isUnreachableHost(error) == expected)
        // Still transient on its own: only the engine, with Graph's answer,
        // counts it toward the fallback.
        if expected {
            #expect(RetryPolicy.classify(error) == .transient(retryAfter: nil))
        }
    }

    // MARK: Lost answers (step 4.4)

    /// Failures, and whether the request may have been carried out all the
    /// same. Typed here: a literal this mixed is too much for the type
    /// checker inside `@Test`.
    static let lostAnswers: [(any Error, Bool)] = [
        // The API answered and refused.
        (APIError.status(400), false),
        (APIError.status(401), false),
        (APIError.status(404), false),
        (APIError.status(408), false),
        (APIError.status(429, retryAfter: .seconds(30)), false),
        // The request never left, or no token went with it.
        (URLError(.notConnectedToInternet), false),
        (URLError(.dataNotAllowed), false),
        (URLError(.internationalRoamingOff), false),
        (URLError(.cannotFindHost), false),
        (URLError(.cannotConnectToHost), false),
        (URLError(.dnsLookupFailed), false),
        (APIError.untrustedHost("example.com"), false),
        (OAuthError.reauthenticationRequired, false),
        (OAuthError.notSignedIn, false),
        (OAuthError.temporarilyUnavailable, false),
        // The answer was lost, or did not say.
        (URLError(.timedOut), true),
        (URLError(.networkConnectionLost), true),
        (URLError(.cancelled), true),
        (URLError(.badServerResponse), true),
        (APIError.status(500), true),
        (APIError.status(503), true),
        (APIError.status(504), true),
        // A 2xx the app could not read: the work was done.
        (APIError.invalidResponse, true),
        (CancellationError(), true),
        (StoreFailure(), true),
    ]

    @Test("Only a failure that proves the request was not carried out rules out a task made all the same", arguments: lostAnswers)
    func mayHaveBeenApplied(error: any Error, expected: Bool) {
        #expect(RetryPolicy.mayHaveBeenApplied(error) == expected)
    }
}
