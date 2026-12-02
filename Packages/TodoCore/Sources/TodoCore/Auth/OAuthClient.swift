import Foundation

/// The three legs of OAuth 2.0 sign-in with PKCE against Microsoft's
/// `/consumers` authority, plus the refresh (PLAN.md §4.3, decision 1).
///
/// 1. `authorizationURL(for:)`: the page to show in the sign-in sheet.
/// 2. `authorizationCode(from:for:)`: reads the redirect the sheet ends on.
/// 3. `redeem(code:verifier:)`: trades the code for the first tokens.
///
/// Then `refresh(refreshToken:for:)` mints an access token per API. This type
/// keeps nothing between calls: storing tokens is `TokenStore`'s job (step 2.2),
/// caching them `AccessTokenProvider`'s (step 2.3).
public struct OAuthClient: Sendable {
    public let configuration: OAuthConfiguration
    private let http: any HTTPClient
    private let now: @Sendable () -> Date

    /// - Parameter now: the clock that dates the expiry of access tokens.
    ///   Tests pass a fixed date.
    public init(
        configuration: OAuthConfiguration,
        http: any HTTPClient,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.http = http
        self.now = now
    }

    // MARK: Sign-in

    /// The Microsoft sign-in page for this attempt, to open in
    /// `ASWebAuthenticationSession`. It asks consent for both APIs at once.
    public func authorizationURL(for attempt: PKCE) -> URL {
        let query = FormEncoding.encode([
            ("client_id", configuration.clientID),
            ("response_type", "code"),
            ("redirect_uri", configuration.redirectURI.absoluteString),
            // The code comes back in the redirect URI's query (the default for a
            // code, written out because Microsoft recommends it).
            ("response_mode", "query"),
            ("scope", OAuthConfiguration.signInScopes.joined(separator: " ")),
            ("state", attempt.state),
            ("code_challenge", attempt.challenge),
            ("code_challenge_method", "S256"),
        ])
        guard let url = URL(string: "\(OAuthConfiguration.authorizeEndpoint.absoluteString)?\(query)") else {
            preconditionFailure("The sign-in URL is not a URL")
        }
        return url
    }

    /// The authorization code in the redirect that ended the sign-in sheet,
    /// such as `com.example.app://auth?code=…&state=…`.
    ///
    /// An error in the redirect is reported whatever its `state`: it carries
    /// no code, so a forged one can only stop a sign-in, and Microsoft does not
    /// document `state` on error redirects. A code is accepted only with the
    /// `state` of this attempt.
    public func authorizationCode(from redirect: URL, for attempt: PKCE) throws -> String {
        let items = URLComponents(url: redirect, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw error == "access_denied" ? OAuthError.accessDenied : OAuthError.rejected(code: error)
        }
        guard value("state") == attempt.state else { throw OAuthError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw OAuthError.invalidResponse }
        return code
    }

    /// Trades the authorization code for the first tokens, and checks that the
    /// account is a personal one.
    ///
    /// - Throws: `OAuthError.notPersonalAccount` for any other account (§4.3,
    ///   guard 4): the tokens are dropped here, before anyone can store them.
    ///   `OAuthError.invalidResponse` if the answer lacks the refresh token or
    ///   the ID token: the app could neither stay signed in nor check the account.
    public func redeem(code: String, verifier: String) async throws -> SignIn {
        let sentAt = now()
        let answer = try await requestToken([
            ("client_id", configuration.clientID),
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", configuration.redirectURI.absoluteString),
            ("code_verifier", verifier),
            // A token request names the scopes of one API only (A8). Graph,
            // because the app calls it first.
            ("scope", (OAuthConfiguration.identityScopes + [APIResource.graph.scope]).joined(separator: " ")),
        ])
        guard let refreshToken = answer.refreshToken, let idToken = answer.idToken else {
            throw OAuthError.invalidResponse
        }
        let account = try IDTokenClaims(idToken: idToken)
        guard account.isPersonalAccount else { throw OAuthError.notPersonalAccount }
        return SignIn(
            accessToken: AccessToken(answer, for: .graph, sentAt: sentAt),
            refreshToken: refreshToken,
            account: account
        )
    }

    // MARK: Refresh

    /// A new access token for `resource`, minted from the refresh token.
    ///
    /// - Throws: `OAuthError.reauthenticationRequired` when the refresh token is
    ///   no longer accepted: only a new sign-in helps.
    public func refresh(refreshToken: String, for resource: APIResource) async throws -> TokenGrant {
        let sentAt = now()
        let answer = try await requestToken([
            ("client_id", configuration.clientID),
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            // offline_access asks for the next refresh token (A3: they rotate).
            ("scope", "\(resource.scope) offline_access"),
        ])
        return TokenGrant(accessToken: AccessToken(answer, for: resource, sentAt: sentAt), refreshToken: answer.refreshToken)
    }

    // MARK: Token endpoint

    /// POSTs a form to the token endpoint and reads the answer.
    private func requestToken(_ fields: [(name: String, value: String)]) async throws -> TokenResponse {
        let request = HTTPRequest(
            method: .post,
            url: OAuthConfiguration.tokenEndpoint,
            headers: ["Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"],
            body: Data(FormEncoding.encode(fields).utf8)
        )
        let response = try await http.send(request)
        guard (200..<300).contains(response.status) else { throw Self.error(from: response) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase  // access_token → accessToken
        guard let answer = try? decoder.decode(TokenResponse.self, from: response.body) else {
            throw OAuthError.invalidResponse
        }
        return answer
    }

    /// What a failed answer of the token endpoint means for the app (A9).
    private static func error(from response: HTTPResponse) -> OAuthError {
        let code = (try? JSONDecoder().decode(OAuthErrorResponse.self, from: response.body))?.error
        switch code {
        case "invalid_grant", "interaction_required", "consent_required":
            return .reauthenticationRequired
        case "temporarily_unavailable":
            return .temporarilyUnavailable
        default:
            break
        }
        if response.status == 429 || (500..<600).contains(response.status) {
            return .temporarilyUnavailable
        }
        return .rejected(code: code)
    }
}

private extension AccessToken {
    init(_ answer: TokenResponse, for resource: APIResource, sentAt: Date) {
        self.init(
            value: answer.accessToken,
            resource: resource,
            expiresAt: sentAt.addingTimeInterval(TimeInterval(answer.expiresIn))
        )
    }
}
