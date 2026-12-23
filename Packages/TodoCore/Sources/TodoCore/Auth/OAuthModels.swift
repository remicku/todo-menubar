import Foundation

/// The two APIs the app calls. One refresh token mints an access token for
/// each, one API per request (design.md A3, A8, S2).
public enum APIResource: Sendable, CaseIterable {
    /// Microsoft Graph, the official API.
    case graph
    /// The undocumented To Do endpoint on `substrate.office.com`, which takes
    /// tokens issued for `outlook.office.com` (design.md S2).
    case substrate

    /// The delegated permission that an access token for this API carries.
    public var scope: String {
        switch self {
        case .graph: "https://graph.microsoft.com/Tasks.ReadWrite"
        case .substrate: "https://outlook.office.com/Tasks.ReadWrite"
        }
    }
}

/// What the app tells Microsoft's sign-in server about itself (design.md §4.3).
public struct OAuthConfiguration: Sendable, Equatable {
    /// The Application (client) ID of the Entra app registration. It comes
    /// from `Config/Local.xcconfig` through the app's `Info.plist`.
    public let clientID: String
    /// The redirect URI's scheme: the bundle identifier (decision 23).
    /// `ASWebAuthenticationSession` waits for a redirect to this scheme.
    public let redirectScheme: String
    /// `<scheme>://auth`, exactly as registered in Entra (README, step 1). It has no
    /// query: Microsoft refuses one for apps that sign in personal accounts (A5).
    public let redirectURI: URL

    public init(clientID: String, redirectScheme: String) {
        guard let redirectURI = URL(string: "\(redirectScheme)://auth") else {
            preconditionFailure("Not a URL scheme: \(redirectScheme)")
        }
        self.clientID = clientID
        self.redirectScheme = redirectScheme
        self.redirectURI = redirectURI
    }

    /// The configuration of a built app, or `nil` when it has no client ID
    /// that can work: the app then says "No client ID configured" and sends
    /// nothing (design.md §4.3).
    ///
    /// - Parameter configuredClientID: the `MSClientID` value of the app's
    ///   `Info.plist`, which the build copies from `MS_CLIENT_ID` in
    ///   `Config/Local.xcconfig`. A client ID is a GUID, so anything else is
    ///   refused: an empty value (the file is missing or the line is blank),
    ///   the all-zero placeholder of `Local.example.xcconfig`, or a pasted
    ///   value with something around it.
    public init?(configuredClientID: String?, redirectScheme: String) {
        guard let configuredClientID,
              let guid = UUID(uuidString: configuredClientID),
              guid != Self.placeholderClientID
        else { return nil }
        self.init(clientID: configuredClientID, redirectScheme: redirectScheme)
    }

    /// The value of `MS_CLIENT_ID` in `Config/Local.example.xcconfig`. The
    /// force unwrap is on fixed text that is a valid GUID.
    static let placeholderClientID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// `/consumers` accepts personal Microsoft accounts only (§4.3, guard 2).
    /// The force unwraps are on fixed text that is a valid URL.
    static let authorizeEndpoint = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize")!
    static let tokenEndpoint = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")!

    /// OpenID Connect, for the ID token that names the account. `offline_access`
    /// is what makes Microsoft return a refresh token.
    static let identityScopes = ["openid", "profile", "offline_access"]

    /// Asked once, on the sign-in page: both APIs, so that one consent covers
    /// them (§4.3, confirmed in M0 E1 and E2).
    static let signInScopes = identityScopes + APIResource.allCases.map(\.scope)
}

/// A short-lived token for one API, sent as `Authorization: Bearer …`. It lives
/// in memory only (design.md §4.3).
public struct AccessToken: Sendable, Equatable {
    public let value: String
    public let resource: APIResource
    /// When Microsoft stops accepting it, counted from the moment the request
    /// was sent, so it errs on the early side.
    public let expiresAt: Date

    public init(value: String, resource: APIResource, expiresAt: Date) {
        self.value = value
        self.resource = resource
        self.expiresAt = expiresAt
    }
}

/// The answer to a refresh: a new access token, and the refresh token that
/// replaces the one sent. Microsoft rotates it at each use (A3): store the new
/// one before anything else, and forget the old one.
public struct TokenGrant: Sendable, Equatable {
    public let accessToken: AccessToken
    /// `nil` if Microsoft sent none (it always has so far): the old one then
    /// stays the one to keep.
    public let refreshToken: String?

    public init(accessToken: AccessToken, refreshToken: String?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}

/// The result of a sign-in: the first tokens and the account they belong to.
/// Only a personal account gets this far (`OAuthClient.redeem`).
public struct SignIn: Sendable, Equatable {
    /// A Graph token, the API the app calls first.
    public let accessToken: AccessToken
    /// The token to keep in the Keychain.
    public let refreshToken: String
    public let account: IDTokenClaims

    public init(accessToken: AccessToken, refreshToken: String, account: IDTokenClaims) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.account = account
    }
}

/// The two claims of the ID token the app reads (design.md A4, §4.3).
public struct IDTokenClaims: Sendable, Equatable {
    /// The tenant the account signed in to (`tid`).
    public let tenantID: String
    /// The address or phone number the person signs in with
    /// (`preferred_username`), shown in the settings. Microsoft says it can
    /// change over time: it names the account for people, it does not identify it.
    public let username: String?

    /// The tenant of every personal Microsoft account (design.md A4).
    public static let personalAccountTenantID = "9188040d-6c67-4c5b-b112-36a304b66dad"

    public var isPersonalAccount: Bool { tenantID == Self.personalAccountTenantID }

    public init(tenantID: String, username: String?) {
        self.tenantID = tenantID
        self.username = username
    }

    /// Reads the claims of an ID token, a JSON Web Token: three base64url parts
    /// separated by dots, the second of which is a JSON object.
    ///
    /// The signature, the third part, is not checked. The token comes straight
    /// from Microsoft's token endpoint over HTTPS, and OpenID Connect Core
    /// §3.1.3.7 accepts that TLS check in place of the signature in this case
    /// (design.md A10).
    ///
    /// - Throws: `OAuthError.invalidResponse` when the text is not an ID token
    ///   or has no `tid`.
    public init(idToken: String) throws {
        struct Payload: Decodable {
            let tid: String
            let preferredUsername: String?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase  // preferred_username → preferredUsername
        let parts = idToken.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let json = Data(base64URLEncoded: String(parts[1])),
              let payload = try? decoder.decode(Payload.self, from: json)
        else { throw OAuthError.invalidResponse }
        self.init(tenantID: payload.tid, username: payload.preferredUsername)
    }
}

/// Why a sign-in or a refresh failed. A failure of the network itself is not
/// here: `HTTPClient` throws it as a `URLError`, unchanged.
public enum OAuthError: Error, Equatable, Sendable {
    /// Only a new sign-in can fix this. The refresh token expired (90 days
    /// unused), was revoked, or died with a password change; or Microsoft wants
    /// the person back on its page for consent or another sign-in step. Token
    /// errors `invalid_grant`, `interaction_required`, `consent_required` (A9).
    case reauthenticationRequired
    /// No refresh token is stored: nobody has signed in yet, or the account
    /// signed out. Like `reauthenticationRequired`, only a sign-in helps, but
    /// nothing failed. `AccessTokenProvider` throws it without asking Microsoft.
    case notSignedIn
    /// The person declined on Microsoft's page (`access_denied`). Not a fault:
    /// the app just stays signed out.
    case accessDenied
    /// The redirect did not bring back the `state` of this attempt. It may be
    /// forged, so its code is not used.
    case stateMismatch
    /// The account is not a personal Microsoft account (§4.3, guard 4). Its
    /// tokens were dropped, never stored.
    case notPersonalAccount
    /// Microsoft is busy or failing: HTTP 429 or 5xx, or `temporarily_unavailable`.
    /// Try again later.
    case temporarilyUnavailable
    /// Microsoft refused the request for a reason that a retry does not fix
    /// (`invalid_client`, `invalid_request`, `invalid_scope`…). `code` is the
    /// OAuth error code, `nil` when the answer had none.
    case rejected(code: String?)
    /// An answer the app cannot use: a token response without the expected
    /// fields, an ID token that cannot be read, a redirect with neither a code
    /// nor an error.
    case invalidResponse
}

// MARK: - Wire format

/// A successful answer of the token endpoint. `expires_in` is a number of
/// seconds; `token_type` is always `Bearer` and `scope` is not needed.
struct TokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?
    let idToken: String?
}

/// The error body of the token endpoint: `{"error": "invalid_grant",
/// "error_description": "AADSTS…", "error_codes": […], …}`. Only the code is
/// read; the description holds trace IDs and a timestamp.
struct OAuthErrorResponse: Decodable {
    let error: String
}
