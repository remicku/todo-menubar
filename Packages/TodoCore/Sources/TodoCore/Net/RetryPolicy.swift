import Foundation

/// What a failed request to Graph or Substrate means for what comes next
/// (PLAN.md §4.4, §4.5, §4.6): the rules every caller shares, as pure functions.
///
/// Nothing here waits or sends anything. `AuthorizedClient` reads the
/// server's `Retry-After` into the error it throws; the sync engine decides
/// when to try a refresh or a write again (steps 3.6, 4.2), from the kind of
/// the failure and that wait, and whether a create must be looked for before
/// it is sent again (step 4.4).
public enum RetryPolicy {
    /// The longest wait the app takes from `Retry-After`. A server may ask for
    /// more; the app tries again after a minute anyway, so that a wrong value
    /// can never stop it for long (PLAN.md step 3.2).
    public static let maximumRetryAfter: Duration = .seconds(60)

    /// The three kinds of failure of PLAN.md §4.4 and §4.6, and cancellation,
    /// which is not a failure.
    public enum FailureKind: Sendable, Equatable {
        /// Try again later: the network, a timeout, Microsoft busy or down
        /// (408, 429, 5xx). `retryAfter` is the wait the server asked for, if
        /// it asked; otherwise the caller's own backoff applies (§4.5). Never
        /// counts toward the fallback of §4.4, and never drops a write.
        case transient(retryAfter: Duration?)
        /// A retry will not help: the API refused the request (4xx), or
        /// answered something the app cannot read. Three of these in a row
        /// on the My Day feed switch to the fallback (§4.4); a write is
        /// dropped and its row shows the error (§4.6).
        case structural
        /// Only a sign-in helps: the API refused a fresh token, Microsoft no
        /// longer accepts the refresh token, or nobody is signed in. The app
        /// shows "Sign-in required" and keeps queued writes (§4.3, §4.6).
        case auth
        /// Not a failure: the work was abandoned. The task was cancelled, or
        /// the account signed out while a token was being refreshed. Drop it
        /// without a word.
        case cancelled
    }

    /// The kind of failure behind `error`, whatever threw it: an API client
    /// (`APIError`, `DecodingError`), the token provider (`OAuthError`,
    /// `CancellationError`), or the network (`URLError`).
    ///
    /// An error the app does not know (a Keychain that cannot be read, for
    /// instance) counts as transient: retrying costs one request a few
    /// minutes later, while calling it structural could drop a write or
    /// switch the panel to the fallback for a local hiccup.
    public static func classify(_ error: any Error) -> FailureKind {
        switch error {
        case let error as APIError:
            switch error {
            case .status(let status, let retryAfter, _):
                return classify(status: status, retryAfter: retryAfter)
            case .invalidResponse, .untrustedHost:
                return .structural
            }
        case is DecodingError:
            // An answer of the wrong shape: the API changed (§4.4).
            return .structural
        case let error as OAuthError:
            switch error {
            case .reauthenticationRequired, .notSignedIn:
                return .auth
            // Only a sign-in throws these, never a refresh; a sign-in is
            // what they ask for anyway.
            case .accessDenied, .stateMismatch, .notPersonalAccount:
                return .auth
            case .temporarilyUnavailable:
                return .transient(retryAfter: nil)
            // The sign-in server answered 200 with something unreadable. It
            // serves both APIs, so this says nothing about the API itself.
            case .invalidResponse:
                return .transient(retryAfter: nil)
            // `invalid_scope`, `invalid_client`…: the request or the app
            // registration needs a fix, which a retry does not bring (A9).
            case .rejected:
                return .structural
            }
        case let error as URLError:
            // URLSession cancels its request when the task that awaits it is
            // cancelled. Every other `URLError` means that no answer came:
            // offline, a timeout, a TLS failure.
            return error.code == .cancelled ? .cancelled : .transient(retryAfter: nil)
        case is CancellationError:
            return .cancelled
        default:
            return .transient(retryAfter: nil)
        }
    }

    /// The waits after one, two, three and four failures in a row (§4.5).
    static let backoffSteps: [Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(60)]
    /// The wait after five failures in a row or more: every five minutes.
    static let slowestBackoff: Duration = .seconds(5 * 60)

    /// How long to wait before trying again after `failures` failures in a
    /// row (one or more): 2 s, 5 s, 15 s, 60 s, then every 5 minutes (§4.5).
    /// A `Retry-After` the server sent wins over it (`delay(after:failures:)`).
    public static func backoff(afterFailures failures: Int) -> Duration {
        backoffSteps.indices.contains(failures - 1) ? backoffSteps[failures - 1] : slowestBackoff
    }

    /// The wait before trying again after a failure of `kind`, the
    /// `failures`-th in a row: the server's `Retry-After` when it sent one,
    /// otherwise the backoff. `nil` when waiting is not the answer: only a
    /// sign-in helps (`.auth`), or nothing failed (`.cancelled`).
    public static func delay(after kind: FailureKind, failures: Int) -> Duration? {
        switch kind {
        case .transient(let retryAfter?):
            retryAfter
        case .transient(nil), .structural:
            backoff(afterFailures: failures)
        case .auth, .cancelled:
            nil
        }
    }

    /// Whether `error` says that the Mac has no connection at all, rather
    /// than that Microsoft did not answer: the indicator then says "Offline"
    /// (grey) instead of "Error" (orange) (§3.1). A timeout or a host that
    /// cannot be found is an error: the Mac may well be online.
    public static func isOffline(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff]
            .contains(error.code)
    }

    /// Whether `error` says that one host could not be reached at all: its
    /// name did not resolve, or it refused the connection. A host blocked
    /// on this Mac or on its network (`/etc/hosts`, a DNS filter) fails so,
    /// at once and every time, while other hosts answer.
    ///
    /// Still a transient failure (`classify`): on its own it may be the
    /// network. The sync engine asks Graph in the same refresh, and counts
    /// it toward the fallback only if Graph answers (§4.4, step 6.6). A
    /// timeout and a lost connection are not in it: a slow or unsteady
    /// network gives them, whatever the host.
    public static func isUnreachableHost(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(error.code)
    }

    /// Whether the request that failed with `error` may have been carried
    /// out by the server all the same: its answer was lost, not refused.
    ///
    /// It matters for a create, the one request that is not safe to send
    /// twice (§4.6): after such a failure, the sync engine asks Graph for
    /// the task before it sends the `POST` again. Erring towards "maybe"
    /// costs one read; erring the other way makes a second task. So only
    /// the failures that prove the request was not carried out say no:
    ///
    /// - an HTTP status below 500: the API answered, and refused (a 429 or
    ///   a 408 too: throttled, or the request never arrived whole);
    /// - no connection at all, or no server found: the request never left;
    /// - a refused token, or a host the token may not go to: nothing was
    ///   sent.
    ///
    /// A 5xx may come after the work was done (a gateway timeout), and an
    /// unreadable 2xx did the work. A timeout, a lost connection, a
    /// cancelled request (the app stopping) and any error the app does not
    /// know are all "maybe".
    public static func mayHaveBeenApplied(_ error: any Error) -> Bool {
        switch error {
        case let error as APIError:
            switch error {
            case .status(let status, _, _):
                return status >= 500
            case .invalidResponse:
                return true
            case .untrustedHost:
                return false
            }
        case let error as URLError:
            return ![
                .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
            ].contains(error.code)
        case is OAuthError:
            // No token, so no request: `AuthorizedClient` asks for the token
            // first, and again after a 401, which the API answers before it
            // acts.
            return false
        default:
            return true
        }
    }

    /// The kind of an HTTP error status. A 401 reaches this point only after
    /// `AuthorizedClient` has retried with a new token.
    static func classify(status: Int, retryAfter: Duration?) -> FailureKind {
        switch status {
        case 401:
            .auth
        // 408 is a server tired of waiting for the request; 429 is
        // throttling (G9); 5xx is the server's own fault.
        case 408, 429, 500...599:
            .transient(retryAfter: retryAfter)
        // 400, 403, 404, 410 and the other 4xx; also a 3xx, since the app
        // follows no redirect (step 2.1) and Microsoft's APIs send none.
        default:
            .structural
        }
    }

    /// Reads a `Retry-After` value (RFC 9110 §10.2.3): a number of seconds,
    /// or an HTTP date.
    ///
    /// The date is read with Foundation's `Date.HTTPFormatStyle`, which takes
    /// the usual form only (`Fri, 15 Jan 2027 08:00:30 GMT`), not the two
    /// obsolete ones the RFC also lists (PLAN.md P21). An unread value means
    /// no wait was asked for: the caller's own backoff then applies, which is
    /// safe.
    ///
    /// - Returns: the wait from `now`, between zero (a date already past) and
    ///   `maximumRetryAfter`; `nil` when the value is neither form.
    static func retryAfter(_ value: String, now: Date) -> Duration? {
        let value = value.trimmingCharacters(in: .whitespaces)
        if !value.isEmpty, value.allSatisfy({ ("0"..."9").contains($0) }) {
            // More digits than an `Int` holds is still a number of seconds:
            // a very long wait, which the cap cuts to a minute.
            guard let seconds = Int(value) else { return maximumRetryAfter }
            return min(.seconds(seconds), maximumRetryAfter)
        }
        guard let date = try? Date(value, strategy: Date.HTTPFormatStyle()) else { return nil }
        let wait = Duration.seconds(date.timeIntervalSince(now))
        return min(max(wait, .zero), maximumRetryAfter)
    }
}
