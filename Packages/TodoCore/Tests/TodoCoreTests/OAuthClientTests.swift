import Foundation
import Testing
import TodoCore

@Suite("OAuth client")
struct OAuthClientTests {
    static let clientID = "11111111-2222-3333-4444-555555555555"
    static let configuration = OAuthConfiguration(clientID: clientID, redirectScheme: "com.remibrenaut.todomenubar")
    /// The fixed "now" of every test: access tokens expire relative to it.
    static let sentAt = Date(timeIntervalSince1970: 1_800_000_000)
    static let personalTenant = IDTokenClaims.personalAccountTenantID

    func client(_ http: FakeHTTPClient) -> OAuthClient {
        OAuthClient(configuration: Self.configuration, http: http, now: { Self.sentAt })
    }

    // MARK: Sign-in URL

    @Test("The sign-in URL carries every parameter, and nothing else")
    func authorizationURL() throws {
        let attempt = PKCE()
        let url = client(FakeHTTPClient()).authorizationURL(for: attempt)

        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "login.microsoftonline.com")
        #expect(components.path == "/consumers/oauth2/v2.0/authorize")
        #expect(try formFields(components.percentEncodedQuery ?? "") == [
            "client_id": Self.clientID,
            "response_type": "code",
            "redirect_uri": "com.remibrenaut.todomenubar://auth",
            "response_mode": "query",
            "scope": "openid profile offline_access "
                + "https://graph.microsoft.com/Tasks.ReadWrite https://outlook.office.com/Tasks.ReadWrite",
            "state": attempt.state,
            "code_challenge": attempt.challenge,
            "code_challenge_method": "S256",
        ])
    }

    @Test("The redirect URI is the bundle identifier as scheme, with no query")
    func redirectURI() {
        let uri = Self.configuration.redirectURI
        #expect(uri.absoluteString == "com.remibrenaut.todomenubar://auth")
        #expect(uri.query() == nil)
    }

    // MARK: The redirect

    @Test("The code is taken when the state is the attempt's")
    func codeFromRedirect() throws {
        let attempt = PKCE()
        let redirect = try #require(URL(string: "com.remibrenaut.todomenubar://auth?code=fake-code&state=\(attempt.state)"))
        #expect(try client(FakeHTTPClient()).authorizationCode(from: redirect, for: attempt) == "fake-code")
    }

    @Test("A code with another state, or with none, is refused", arguments: ["&state=forged", ""])
    func forgedRedirect(stateParameter: String) throws {
        let redirect = try #require(URL(string: "com.remibrenaut.todomenubar://auth?code=fake-code\(stateParameter)"))
        #expect(throws: OAuthError.stateMismatch) {
            try client(FakeHTTPClient()).authorizationCode(from: redirect, for: PKCE())
        }
    }

    @Test("An error in the redirect is reported", arguments: [
        ("access_denied", OAuthError.accessDenied),
        ("server_error", OAuthError.rejected(code: "server_error")),
    ])
    func redirectError(code: String, expected: OAuthError) throws {
        let redirect = try #require(URL(string: "com.remibrenaut.todomenubar://auth?error=\(code)&error_description=Some+text"))
        #expect(throws: expected) {
            try client(FakeHTTPClient()).authorizationCode(from: redirect, for: PKCE())
        }
    }

    @Test("A redirect with the right state but no code is unusable")
    func redirectWithoutCode() throws {
        let attempt = PKCE()
        let redirect = try #require(URL(string: "com.remibrenaut.todomenubar://auth?state=\(attempt.state)"))
        #expect(throws: OAuthError.invalidResponse) {
            try client(FakeHTTPClient()).authorizationCode(from: redirect, for: attempt)
        }
    }

    // MARK: Redeeming the code

    @Test("Redeeming a code posts the form Microsoft documents")
    func redeemRequest() async throws {
        let http = FakeHTTPClient(try tokenAnswer(idToken: fakeIDToken(tenant: Self.personalTenant)))
        // Characters that a form must escape, in case a real code ever holds them.
        let code = "M.C5_BAY.2.U.a+b&c=d e!*$%é"
        _ = try await client(http).redeem(code: code, verifier: "fake-verifier")

        let request = try #require(await http.requests.first)
        #expect(request.method == .post)
        #expect(request.url.absoluteString == "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")
        #expect(request.headers["Content-Type"] == "application/x-www-form-urlencoded")
        #expect(try formFields(body(of: request)) == [
            "client_id": Self.clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": "com.remibrenaut.todomenubar://auth",
            "code_verifier": "fake-verifier",
            "scope": "openid profile offline_access https://graph.microsoft.com/Tasks.ReadWrite",
        ])
    }

    @Test("A personal account gets its tokens and its name")
    func redeemPersonalAccount() async throws {
        let idToken = fakeIDToken(tenant: Self.personalTenant, username: "someone@example.com")
        let http = FakeHTTPClient(try tokenAnswer(idToken: idToken))

        let signIn = try await client(http).redeem(code: "fake-code", verifier: "fake-verifier")

        #expect(signIn == SignIn(
            accessToken: AccessToken(value: "fake-access-token", resource: .graph, expiresAt: Self.sentAt + 3599),
            refreshToken: "fake-refresh-token-2",
            account: IDTokenClaims(tenantID: Self.personalTenant, username: "someone@example.com")
        ))
    }

    @Test("Any other tenant is refused, tokens included", arguments: [
        "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",  // a school's tenant
        "9188040d-6c67-4c5b-b112-36a304b66dae",  // one character away from the personal tenant
        "",
    ])
    func redeemOtherTenant(tenant: String) async throws {
        let http = FakeHTTPClient(try tokenAnswer(idToken: fakeIDToken(tenant: tenant)))
        await #expect(throws: OAuthError.notPersonalAccount) {
            try await client(http).redeem(code: "fake-code", verifier: "fake-verifier")
        }
    }

    @Test("A sign-in answer without a refresh token or an ID token is unusable")
    func redeemIncompleteAnswer() async throws {
        let noRefreshToken = try tokenAnswer(refreshToken: nil, idToken: fakeIDToken(tenant: Self.personalTenant))
        let noIDToken = try tokenAnswer(idToken: nil)
        for answer in [noRefreshToken, noIDToken] {
            await #expect(throws: OAuthError.invalidResponse) {
                try await client(FakeHTTPClient(answer)).redeem(code: "fake-code", verifier: "fake-verifier")
            }
        }
    }

    @Test("An expired or already used code means signing in again")
    func redeemExpiredCode() async throws {
        let http = FakeHTTPClient(try .json(400, ["error": "invalid_grant"]))
        await #expect(throws: OAuthError.reauthenticationRequired) {
            try await client(http).redeem(code: "fake-code", verifier: "fake-verifier")
        }
    }

    // MARK: Refresh

    @Test("A refresh asks for one API and for the next refresh token", arguments: APIResource.allCases)
    func refresh(resource: APIResource) async throws {
        let http = FakeHTTPClient(try tokenAnswer())

        let grant = try await client(http).refresh(refreshToken: "fake-refresh-token", for: resource)

        #expect(grant == TokenGrant(
            accessToken: AccessToken(value: "fake-access-token", resource: resource, expiresAt: Self.sentAt + 3599),
            refreshToken: "fake-refresh-token-2"
        ))
        let request = try #require(await http.requests.first)
        #expect(request.method == .post)
        #expect(request.url.absoluteString == "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")
        #expect(try formFields(body(of: request)) == [
            "client_id": Self.clientID,
            "grant_type": "refresh_token",
            "refresh_token": "fake-refresh-token",
            "scope": "\(resource.scope) offline_access",
        ])
    }

    @Test("A refresh answer without a new refresh token says so")
    func refreshWithoutRotation() async throws {
        let http = FakeHTTPClient(try tokenAnswer(refreshToken: nil))
        let grant = try await client(http).refresh(refreshToken: "fake-refresh-token", for: .graph)
        #expect(grant.refreshToken == nil)
    }

    // MARK: Errors

    @Test("What each failed answer of the token endpoint means", arguments: [
        (400, #"{"error":"invalid_grant","error_description":"AADSTS70000: expired"}"#, OAuthError.reauthenticationRequired),
        (400, #"{"error":"interaction_required"}"#, OAuthError.reauthenticationRequired),
        (400, #"{"error":"consent_required"}"#, OAuthError.reauthenticationRequired),
        (503, #"{"error":"temporarily_unavailable"}"#, OAuthError.temporarilyUnavailable),
        (500, "<html>Internal Server Error</html>", OAuthError.temporarilyUnavailable),
        (429, "", OAuthError.temporarilyUnavailable),
        (401, #"{"error":"invalid_client"}"#, OAuthError.rejected(code: "invalid_client")),
        (400, #"{"error":"invalid_scope"}"#, OAuthError.rejected(code: "invalid_scope")),
        (400, "Bad Request", OAuthError.rejected(code: nil)),
        (200, "not JSON", OAuthError.invalidResponse),
        (200, #"{"token_type":"Bearer","expires_in":3599}"#, OAuthError.invalidResponse),
    ])
    func failedAnswer(status: Int, body: String, expected: OAuthError) async {
        let http = FakeHTTPClient(.text(status, body))
        await #expect(throws: expected) {
            try await client(http).refresh(refreshToken: "fake-refresh-token", for: .graph)
        }
    }

    @Test("A network failure comes through as it is, not as an OAuth error")
    func networkFailure() async {
        let offline = FakeHTTPClient()  // no answer prepared: it throws URLError
        await #expect(throws: URLError.self) {
            try await client(offline).refresh(refreshToken: "fake-refresh-token", for: .graph)
        }
    }
}

@Suite("ID token")
struct IDTokenClaimsTests {
    static let personalTenant = IDTokenClaims.personalAccountTenantID

    // With these addresses the payload's base64url length leaves 3, 0 and 2
    // characters past a group of four: every padding case of base64url.
    @Test("Reads the tenant and the username, whatever the padding", arguments: [
        "a@example.com", "ab@example.com", "abc@example.com",
    ])
    func claims(username: String) throws {
        let claims = try IDTokenClaims(idToken: fakeIDToken(tenant: Self.personalTenant, username: username))
        #expect(claims == IDTokenClaims(tenantID: Self.personalTenant, username: username))
        #expect(claims.isPersonalAccount)
    }

    @Test("Reads the two characters of base64url that base64 writes differently")
    func base64URLAlphabet() throws {
        // A claim the app does not read, chosen so that the payload holds both `-` and `_`.
        let json = #"{"tid":"\#(Self.personalTenant)","preferred_username":"someone@example.com","name":"???>>"}"#
        let token = fakeIDToken(json: json)
        let payload = token.split(separator: ".")[1]
        try #require(payload.contains("-") && payload.contains("_"))
        #expect(try IDTokenClaims(idToken: token).username == "someone@example.com")
    }

    @Test("The username is optional")
    func noUsername() throws {
        let claims = try IDTokenClaims(idToken: fakeIDToken(tenant: Self.personalTenant))
        #expect(claims.username == nil)
    }

    @Test("Only the personal tenant is a personal account")
    func otherTenant() {
        #expect(!IDTokenClaims(tenantID: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", username: nil).isPersonalAccount)
    }

    static let unreadable: [String] = [
        "",
        "not-a-token",
        "two.parts",
        "x.\(base64URL(#"{"tid":"x"}"#)).y.z",  // four parts
        "x.%%%.y",  // not base64url
        "x.\(base64URL("not JSON")).y",
        "x.\(base64URL(#"{"preferred_username":"someone@example.com"}"#)).y",  // no tenant
    ]

    @Test("Anything else is not an ID token", arguments: unreadable)
    func unreadableToken(token: String) {
        #expect(throws: OAuthError.invalidResponse) { try IDTokenClaims(idToken: token) }
    }
}

// MARK: - Helpers

/// A successful answer of the token endpoint, with fake values.
func tokenAnswer(
    accessToken: String = "fake-access-token",
    refreshToken: String? = "fake-refresh-token-2",
    idToken: String? = nil
) throws -> HTTPResponse {
    var fields: [String: Any] = [
        "token_type": "Bearer",
        "scope": "https://graph.microsoft.com/Tasks.ReadWrite",
        "expires_in": 3599,
        "ext_expires_in": 3599,
        "access_token": accessToken,
    ]
    fields["refresh_token"] = refreshToken
    fields["id_token"] = idToken
    return try .json(200, fields)
}

/// An unsigned ID token, built at run time: `scripts/check_repo.py` refuses
/// any token-shaped text written in the repository.
func fakeIDToken(tenant: String, username: String? = nil) -> String {
    let usernameField = username.map { #","preferred_username":"\#($0)""# } ?? ""
    return fakeIDToken(json: #"{"tid":"\#(tenant)"\#(usernameField)}"#)
}

func fakeIDToken(json: String) -> String {
    [#"{"alg":"none","typ":"JWT"}"#, json].map(base64URL).joined(separator: ".") + ".fake-signature"
}

func base64URL(_ text: String) -> String {
    Data(text.utf8).base64EncodedString()
        .replacing("+", with: "-")
        .replacing("/", with: "_")
        .replacing("=", with: "")
}

/// The body of a request, as text.
func body(of request: HTTPRequest) throws -> String {
    String(decoding: try #require(request.body), as: UTF8.self)
}

/// Reads a form the way a server does, `+` being a space: a character the
/// encoder forgot to escape then comes out as a wrong value.
func formFields(_ form: String) throws -> [String: String] {
    var fields: [String: String] = [:]
    for pair in form.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        try #require(parts.count == 2, "no = in \(pair)")
        let name = try #require(String(parts[0]).replacing("+", with: " ").removingPercentEncoding)
        let value = try #require(String(parts[1]).replacing("+", with: " ").removingPercentEncoding)
        try #require(fields[name] == nil, "\(name) appears twice")
        fields[name] = value
    }
    return fields
}
